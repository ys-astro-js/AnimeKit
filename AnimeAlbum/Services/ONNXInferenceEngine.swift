import Accelerate
import CoreML
import Foundation
import onnxruntime_objc
import UIKit

actor ONNXInferenceEngine: InferenceEngine {
    private let detectorRunner: ORTModelRunner
    private let featureRunner: ORTModelRunner
    private let metricRunner: ORTModelRunner
    private let detectorBackend: InferenceBackend
    private let featureBackend: InferenceBackend
    private let metricBackend: InferenceBackend
    private let bundle: Bundle
    private var detectorB1IsWarmed = false
    private var featureB1IsWarmed = false
    private let imageSize = 640
    private let featureSize = 384

    init(bundle: Bundle = .main) throws {
        self.bundle = bundle
        guard MLComputeDevice.allComputeDevices.contains(where: { device in
            if case .neuralEngine = device { return true }
            return false
        }) else {
            throw AnalysisError.neuralEngineUnavailable
        }
        let environment = try ORTEnv(loggingLevel: .warning)
        let coreMLCacheDirectory = try Self.coreMLCacheDirectory(bundle: bundle)
        let detector = try Self.makeSession(
            environment: environment,
            path: Self.modelURL("head_detect_v2.0_n", bundle: bundle).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: true
        )
        detectorBackend = detector.backend
        detectorRunner = detector.runner
        let feature = try Self.makeSession(
            environment: environment,
            path: Self.modelURL("ccip_caformer_24_feat", bundle: bundle).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: true,
            computeUnits: "CPUAndGPU"
        )
        featureBackend = feature.backend
        featureRunner = feature.runner
        let metric = try Self.makeSession(
            environment: environment,
            path: Self.modelURL("ccip_caformer_24_metrics", bundle: bundle).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: false
        )
        metricBackend = metric.backend
        metricRunner = metric.runner
    }

    func runtimeReport() -> InferenceRuntimeReport {
        InferenceRuntimeReport(
            detector: detectorBackend,
            featureExtractor: featureBackend,
            metric: metricBackend,
            neuralEngineAvailable: MLComputeDevice.allComputeDevices.contains { device in
                if case .neuralEngine = device { return true }
                return false
            }
        )
    }

    func computePlanReports() async throws -> [ComputePlanReport] {
        try await CoreMLComputePlanAnalyzer.productionReports(bundle: bundle)
    }

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        let input = ORTFloatTensorBuffer(count: 3 * imageSize * imageSize)
        let transform = try autoreleasepool {
            try ImageTensorFactory.yoloTensor(
                image: image,
                size: imageSize,
                into: input.mutablePointer
            )
        }
        let outputs = try await detectorRunner.run(
            inputBuffer: input,
            inputShape: [1, 3, imageSize, imageSize],
            inputName: "images",
            outputNames: ["output0"]
        )
        guard let output = outputs["output0"] else {
            throw AnalysisError.invalidModelOutput("output0")
        }
        let predictions = try decodeYOLO(
            values: output.values,
            shape: output.shape,
            transform: transform
        )
        return YOLOPostprocessor.nonMaximumSuppression(predictions).compactMap { prediction in
            let corners = prediction.corners
            let minX = max(0, corners.0 / Float(transform.originalWidth))
            let minY = max(0, corners.1 / Float(transform.originalHeight))
            let maxX = min(1, corners.2 / Float(transform.originalWidth))
            let maxY = min(1, corners.3 / Float(transform.originalHeight))
            guard maxX > minX, maxY > minY else { return nil }
            let box = NormalizedBox(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
                .padded(by: AppConstants.headPaddingRatio)
            return HeadDetection(
                id: UUID(),
                assetIdentifier: "",
                box: box,
                confidence: prediction.confidence,
                embedding: []
            )
        }
    }

    func crop(_ image: UIImage, to detection: HeadDetection) async throws -> UIImage {
        try autoreleasepool {
            try ImageTensorFactory.croppedImage(image: image, normalizedBox: detection.box)
        }
    }

    func prepareEmbeddingInput(from croppedImage: UIImage) async throws -> [Float] {
        try autoreleasepool {
            try ImageTensorFactory.ccipTensor(croppedImage: croppedImage, size: featureSize)
        }
    }

    func extractEmbedding(from input: [Float]) async throws -> [Float] {
        try await featureEmbedding(from: input)
    }

    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float] {
        let input = ORTFloatTensorBuffer(count: 3 * featureSize * featureSize)
        try autoreleasepool {
            try ImageTensorFactory.ccipTensor(
                image: image,
                normalizedBox: detection.box,
                size: featureSize,
                into: input.mutablePointer
            )
        }
        return try await featureEmbedding(from: input)
    }

    func pairwiseDistances(for embeddings: [[Float]]) async throws -> [[Float]] {
        guard !embeddings.isEmpty else { return [] }
        let values = try validateAndFlatten(embeddings)
        let outputs = try await metricRunner.run(
            inputValues: values,
            inputShape: [embeddings.count, AppConstants.embeddingDimensions],
            inputName: "input",
            outputNames: ["output"]
        )
        guard let output = outputs["output"] else {
            throw AnalysisError.invalidModelOutput("CCIP metric output")
        }
        guard output.values.count == embeddings.count * embeddings.count else {
            throw AnalysisError.invalidModelOutput("CCIP 거리 행렬")
        }
        return stride(from: 0, to: output.values.count, by: embeddings.count).map {
            Array(output.values[$0..<($0 + embeddings.count)])
        }
    }

    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float] {
        guard !candidates.isEmpty else { return [] }
        let matrix = try await pairwiseDistances(for: [query] + candidates)
        return Array(matrix[0].dropFirst())
    }

    func prepareBenchmarkModels() async throws {
        if !detectorB1IsWarmed {
            _ = try await detectorRunner.run(
                inputValues: [Float](
                    repeating: 0,
                    count: 3 * imageSize * imageSize
                ),
                inputShape: [1, 3, imageSize, imageSize],
                inputName: "images",
                outputNames: ["output0"]
            )
            detectorB1IsWarmed = true
        }

        if !featureB1IsWarmed {
            _ = try await featureRunner.run(
                inputValues: [Float](
                    repeating: 0,
                    count: 3 * featureSize * featureSize
                ),
                inputShape: [1, 3, featureSize, featureSize],
                inputName: "input",
                outputNames: ["output"]
            )
            featureB1IsWarmed = true
        }
    }

    func benchmarkComputeUnits() async -> BenchmarkComputeUnitReport {
        BenchmarkComputeUnitReport(
            detector: "ONNX Runtime Core ML EP · CPU+Neural Engine",
            embedding: "ONNX Runtime Core ML EP · CPU+GPU"
        )
    }

    func benchmarkDetection(
        in images: [UIImage]
    ) async throws -> DetectionBenchmarkResult {
        try await benchmarkSingleDetections(in: images)
    }

    func benchmarkEmbeddings(
        for items: [BenchmarkEmbeddingItem]
    ) async throws -> EmbeddingBenchmarkResult {
        try await benchmarkSingleEmbeddings(for: items)
    }

    private func benchmarkSingleDetections(
        in images: [UIImage]
    ) async throws -> DetectionBenchmarkResult {
        let clock = ContinuousClock()
        var preprocessingSeconds: TimeInterval = 0
        var inferenceSeconds: TimeInterval = 0
        var postprocessingSeconds: TimeInterval = 0
        var detectionsByImage: [[HeadDetection]] = []
        detectionsByImage.reserveCapacity(images.count)

        for image in images {
            try Task.checkCancellation()
            let preprocessingStarted = clock.now
            let input = ORTFloatTensorBuffer(count: 3 * imageSize * imageSize)
            let transform = try ImageTensorFactory.yoloTensor(
                image: image,
                size: imageSize,
                into: input.mutablePointer
            )
            preprocessingSeconds += Self.seconds(
                preprocessingStarted.duration(to: clock.now)
            )
            BenchmarkResourceSampler.recordActiveMemorySnapshot()

            let inferenceStarted = clock.now
            let outputs = try await detectorRunner.run(
                inputBuffer: input,
                inputShape: [1, 3, imageSize, imageSize],
                inputName: "images",
                outputNames: ["output0"]
            )
            inferenceSeconds += Self.seconds(inferenceStarted.duration(to: clock.now))
            BenchmarkResourceSampler.recordActiveMemorySnapshot()

            let postprocessingStarted = clock.now
            guard let output = outputs["output0"] else {
                throw AnalysisError.invalidModelOutput("output0")
            }
            let predictions = try decodeYOLO(
                values: output.values,
                shape: output.shape,
                transform: transform
            )
            let detections = YOLOPostprocessor.nonMaximumSuppression(predictions).compactMap {
                prediction -> HeadDetection? in
                let corners = prediction.corners
                let minX = max(0, corners.0 / Float(transform.originalWidth))
                let minY = max(0, corners.1 / Float(transform.originalHeight))
                let maxX = min(1, corners.2 / Float(transform.originalWidth))
                let maxY = min(1, corners.3 / Float(transform.originalHeight))
                guard maxX > minX, maxY > minY else { return nil }
                let box = NormalizedBox(
                    minX: minX,
                    minY: minY,
                    maxX: maxX,
                    maxY: maxY
                ).padded(by: AppConstants.headPaddingRatio)
                return HeadDetection(
                    id: UUID(),
                    assetIdentifier: "",
                    box: box,
                    confidence: prediction.confidence,
                    embedding: []
                )
            }
            detectionsByImage.append(detections)
            postprocessingSeconds += Self.seconds(
                postprocessingStarted.duration(to: clock.now)
            )
            await Task.yield()
        }

        return DetectionBenchmarkResult(
            detectionsByImage: detectionsByImage,
            measurements: [
                BenchmarkMeasurement(
                    stage: .detectionPreprocessing,
                    elapsedSeconds: preprocessingSeconds,
                    operationCount: images.count
                ),
                BenchmarkMeasurement(
                    stage: .detection,
                    elapsedSeconds: inferenceSeconds,
                    operationCount: images.count
                ),
                BenchmarkMeasurement(
                    stage: .detectionPostprocessing,
                    elapsedSeconds: postprocessingSeconds,
                    operationCount: images.count
                ),
            ]
        )
    }

    private func benchmarkSingleEmbeddings(
        for items: [BenchmarkEmbeddingItem]
    ) async throws -> EmbeddingBenchmarkResult {
        let clock = ContinuousClock()
        var preprocessingSeconds: TimeInterval = 0
        var inferenceSeconds: TimeInterval = 0
        var embeddings: [[Float]] = []
        embeddings.reserveCapacity(items.count)

        for item in items {
            try Task.checkCancellation()
            let preprocessingStarted = clock.now
            let input = ORTFloatTensorBuffer(count: 3 * featureSize * featureSize)
            try ImageTensorFactory.ccipTensor(
                image: item.image,
                normalizedBox: item.detection.box,
                size: featureSize,
                into: input.mutablePointer
            )
            preprocessingSeconds += Self.seconds(
                preprocessingStarted.duration(to: clock.now)
            )
            BenchmarkResourceSampler.recordActiveMemorySnapshot()

            let inferenceStarted = clock.now
            let outputs = try await featureRunner.run(
                inputBuffer: input,
                inputShape: [1, 3, featureSize, featureSize],
                inputName: "input",
                outputNames: ["output"]
            )
            guard let output = outputs["output"] else {
                throw AnalysisError.invalidModelOutput("CCIP output")
            }
            let embedding = output.values
            guard embedding.count == AppConstants.embeddingDimensions else {
                throw AnalysisError.invalidEmbeddingDimension(embedding.count)
            }
            embeddings.append(embedding)
            inferenceSeconds += Self.seconds(inferenceStarted.duration(to: clock.now))
            BenchmarkResourceSampler.recordActiveMemorySnapshot()
            await Task.yield()
        }

        return EmbeddingBenchmarkResult(
            embeddings: embeddings,
            measurements: [
                BenchmarkMeasurement(
                    stage: .embeddingPreprocessing,
                    elapsedSeconds: preprocessingSeconds,
                    operationCount: items.count
                ),
                BenchmarkMeasurement(
                    stage: .embedding,
                    elapsedSeconds: inferenceSeconds,
                    operationCount: items.count
                ),
            ]
        )
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds)
            + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }

    private func featureEmbedding(from inputTensor: [Float]) async throws -> [Float] {
        let outputs = try await featureRunner.run(
            inputValues: inputTensor,
            inputShape: [1, 3, featureSize, featureSize],
            inputName: "input",
            outputNames: ["output"]
        )
        guard let output = outputs["output"] else {
            throw AnalysisError.invalidModelOutput("CCIP output")
        }
        let embedding = output.values
        guard embedding.count == AppConstants.embeddingDimensions else {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        return embedding
    }

    private func featureEmbedding(from inputBuffer: ORTFloatTensorBuffer) async throws -> [Float] {
        let outputs = try await featureRunner.run(
            inputBuffer: inputBuffer,
            inputShape: [1, 3, featureSize, featureSize],
            inputName: "input",
            outputNames: ["output"]
        )
        guard let output = outputs["output"] else {
            throw AnalysisError.invalidModelOutput("CCIP output")
        }
        let embedding = output.values
        guard embedding.count == AppConstants.embeddingDimensions else {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        return embedding
    }

    private func decodeYOLO(values: [Float], shape: [Int], transform: LetterboxTransform) throws -> [YOLOPrediction] {
        guard shape.count == 3, shape[0] == 1 else { throw AnalysisError.invalidModelOutput("YOLO shape \(shape)") }
        let channelFirst: Bool
        let anchors: Int
        if shape[1] == 5 { channelFirst = true; anchors = shape[2] }
        else if shape[2] == 5 { channelFirst = false; anchors = shape[1] }
        else { throw AnalysisError.invalidModelOutput("YOLO channels \(shape)") }
        func value(_ anchor: Int, _ channel: Int) -> Float {
            channelFirst ? values[channel * anchors + anchor] : values[anchor * 5 + channel]
        }
        return (0..<anchors).compactMap { anchor in
            let confidence = value(anchor, 4)
            guard confidence >= AppConstants.detectorConfidence else { return nil }
            return YOLOPrediction(
                centerX: (value(anchor, 0) - transform.padX) / transform.scale,
                centerY: (value(anchor, 1) - transform.padY) / transform.scale,
                width: value(anchor, 2) / transform.scale,
                height: value(anchor, 3) / transform.scale,
                confidence: confidence
            )
        }
    }

    private func validateAndFlatten(_ embeddings: [[Float]]) throws -> [Float] {
        for embedding in embeddings where embedding.count != AppConstants.embeddingDimensions {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        return embeddings.flatMap { $0 }
    }

    private struct SessionSetup {
        let runner: ORTModelRunner
        let backend: InferenceBackend
    }

    private static func makeSession(
        environment: ORTEnv,
        path: String,
        coreMLCacheDirectory: URL,
        requiresStaticInputShapes: Bool,
        computeUnits: String = "CPUAndNeuralEngine"
    ) throws -> SessionSetup {
        let modelName = URL(fileURLWithPath: path).lastPathComponent
        do {
            let options = try ORTSessionOptions()
            try options.setGraphOptimizationLevel(.all)
            try options.addConfigEntry(withKey: "session.disable_cpu_ep_fallback", value: "1")
            let providerOptions = [
                "MLComputeUnits": computeUnits,
                "ModelFormat": "MLProgram",
                "RequireStaticInputShapes": requiresStaticInputShapes ? "1" : "0",
                "EnableOnSubgraphs": "0",
                "SpecializationStrategy": "FastPrediction",
                "ModelCacheDirectory": coreMLCacheDirectory.path
            ]
            try options.appendCoreMLExecutionProvider(withOptionsV2: providerOptions)
            let session = try ORTSession(env: environment, modelPath: path, sessionOptions: options)
            NSLog(
                "AnimeAlbum: %@ loaded as a full Core ML MLProgram on %@ with CPU EP fallback disabled",
                modelName,
                computeUnits
            )
            return SessionSetup(
                runner: ORTModelRunner(sessionBox: SendableORTSession(session)),
                backend: .coreMLProgram
            )
        } catch {
            throw AnalysisError.neuralEngineModelUnavailable(modelName, error.localizedDescription)
        }
    }

    private static func coreMLCacheDirectory(bundle: Bundle) throws -> URL {
        let fileManager = FileManager.default
        let cachesDirectory = try fileManager.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let buildVersion = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "development"
        let directory = cachesDirectory
            .appendingPathComponent("CoreMLModelCache", isDirectory: true)
            .appendingPathComponent("build-\(buildVersion)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func modelURL(_ name: String, bundle: Bundle) throws -> URL {
        guard let url = bundle.url(forResource: name, withExtension: "onnx") else { throw AnalysisError.modelResourceMissing(name) }
        return url
    }
}

private struct ORTModelOutput: Sendable {
    let values: [Float]
    let shape: [Int]
}

/// ORTSession does not declare Sendable, but ownership is transferred once and
/// the wrapped session is only touched by its ORTModelRunner actor afterwards.
private final class SendableORTSession: @unchecked Sendable {
    let value: ORTSession

    init(_ value: ORTSession) {
        self.value = value
    }
}

/// Owns the backing bytes for one ORT tensor. Image preprocessing writes into
/// this storage directly, and ownership is then handed to an ORT runner.
private final class ORTFloatTensorBuffer: @unchecked Sendable {
    let data: NSMutableData
    let count: Int

    init(count: Int) {
        self.count = count
        data = NSMutableData(length: count * MemoryLayout<Float>.stride)!
    }

    init(values: [Float]) {
        count = values.count
        data = values.withUnsafeBufferPointer { values in
            NSMutableData(
                bytes: values.baseAddress,
                length: values.count * MemoryLayout<Float>.stride
            )
        }
    }

    var mutablePointer: UnsafeMutablePointer<Float> {
        data.mutableBytes.assumingMemoryBound(to: Float.self)
    }
}

/// Keeps each ORT session on its own executor. Detector and feature extraction
/// can therefore overlap while each individual session remains serialized.
private actor ORTModelRunner {
    private let session: ORTSession

    init(sessionBox: SendableORTSession) {
        session = sessionBox.value
    }

    func run(
        inputValues: [Float],
        inputShape: [Int],
        inputName: String,
        outputNames: [String]
    ) throws -> [String: ORTModelOutput] {
        try run(
            inputBuffer: ORTFloatTensorBuffer(values: inputValues),
            inputShape: inputShape,
            inputName: inputName,
            outputNames: outputNames
        )
    }

    func run(
        inputBuffer: ORTFloatTensorBuffer,
        inputShape: [Int],
        inputName: String,
        outputNames: [String]
    ) throws -> [String: ORTModelOutput] {
        guard inputShape.reduce(1, *) == inputBuffer.count else {
            throw AnalysisError.invalidModelOutput("ORT input shape \(inputShape)")
        }
        let input = try Self.ortValue(inputBuffer, shape: inputShape)
        let outputs = try session.run(
            withInputs: [inputName: input],
            outputNames: Set(outputNames),
            runOptions: nil
        )
        return try outputs.reduce(into: [:]) { result, item in
            let shape = try item.value.tensorTypeAndShapeInfo().shape.map {
                $0.intValue
            }
            result[item.key] = ORTModelOutput(
                values: try Self.floatArray(item.value),
                shape: shape
            )
        }
    }

    private static func ortValue(
        _ inputBuffer: ORTFloatTensorBuffer,
        shape: [Int]
    ) throws -> ORTValue {
        return try ORTValue(
            tensorData: inputBuffer.data,
            elementType: .float,
            shape: shape.map { NSNumber(value: $0) }
        )
    }

    private static func floatArray(_ value: ORTValue) throws -> [Float] {
        let data = try value.tensorData()
        let count = data.length / MemoryLayout<Float>.stride
        var result = [Float](repeating: 0, count: count)
        result.withUnsafeMutableBytes { bytes in
            data.getBytes(bytes.baseAddress!, length: data.length)
        }
        return result
    }
}

struct LetterboxTransform: Sendable {
    let scale: Float
    let padX: Float
    let padY: Float
    let originalWidth: Int
    let originalHeight: Int
}

enum ImageTensorFactory {
    static func yoloTensor(image: UIImage, size: Int) throws -> (tensor: [Float], transform: LetterboxTransform) {
        var tensor = [Float](repeating: 0, count: 3 * size * size)
        let transform = try tensor.withUnsafeMutableBufferPointer { destination in
            try yoloTensor(image: image, size: size, into: destination.baseAddress!)
        }
        return (tensor, transform)
    }

    static func yoloTensor(
        image: UIImage,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws -> LetterboxTransform {
        let cgImage = try normalizedCGImage(image)
        let originalWidth = cgImage.width, originalHeight = cgImage.height
        let scale = min(Float(size) / Float(originalWidth), Float(size) / Float(originalHeight))
        let scaledWidth = Int((Float(originalWidth) * scale).rounded())
        let scaledHeight = Int((Float(originalHeight) * scale).rounded())
        let padX = (size - scaledWidth) / 2, padY = (size - scaledHeight) / 2
        let rgba = try renderRGBA(width: size, height: size, background: 114) { context in
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: padX, y: padY, width: scaledWidth, height: scaledHeight))
        }
        try normalizedPlanarRGB(
            rgba: rgba,
            width: size,
            height: size,
            maximum: [1, 1, 1, 1],
            minimum: [0, 0, 0, 0],
            into: destination
        )
        return LetterboxTransform(
            scale: scale,
            padX: Float(padX),
            padY: Float(padY),
            originalWidth: originalWidth,
            originalHeight: originalHeight
        )
    }

    static func ccipTensor(image: UIImage, normalizedBox: NormalizedBox, size: Int) throws -> [Float] {
        let crop = try croppedImage(image: image, normalizedBox: normalizedBox)
        return try ccipTensor(croppedImage: crop, size: size)
    }

    static func ccipTensor(
        image: UIImage,
        normalizedBox: NormalizedBox,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        let crop = try croppedImage(image: image, normalizedBox: normalizedBox)
        try ccipTensor(croppedImage: crop, size: size, into: destination)
    }

    static func croppedImage(image: UIImage, normalizedBox: NormalizedBox) throws -> UIImage {
        let source = try normalizedCGImage(image)
        let rect = CGRect(
            x: normalizedBox.cgRect.minX * CGFloat(source.width), y: normalizedBox.cgRect.minY * CGFloat(source.height),
            width: normalizedBox.cgRect.width * CGFloat(source.width), height: normalizedBox.cgRect.height * CGFloat(source.height)
        ).integral.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        guard !rect.isEmpty, let crop = source.cropping(to: rect) else { throw AnalysisError.imageUnavailable }
        return UIImage(cgImage: crop, scale: 1, orientation: .up)
    }

    static func ccipTensor(croppedImage: UIImage, size: Int) throws -> [Float] {
        var tensor = [Float](repeating: 0, count: 3 * size * size)
        try tensor.withUnsafeMutableBufferPointer { destination in
            try ccipTensor(
                croppedImage: croppedImage,
                size: size,
                into: destination.baseAddress!
            )
        }
        return tensor
    }

    static func ccipTensor(
        croppedImage: UIImage,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        let crop = try normalizedCGImage(croppedImage)
        let rgba = try renderRGBA(width: size, height: size, background: 0) { context in
            context.interpolationQuality = .medium
            context.draw(crop, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]
        let minimum = zip(mean, standardDeviation).map { -$0 / $1 }
        let maximum = zip(mean, standardDeviation).map { (1 - $0) / $1 }
        try normalizedPlanarRGB(
            rgba: rgba,
            width: size,
            height: size,
            maximum: maximum + [1],
            minimum: minimum + [0],
            into: destination
        )
    }

    private static func normalizedCGImage(_ image: UIImage) throws -> CGImage {
        let normalized = image.normalizedForPixelCoordinates()
        guard let cgImage = normalized.cgImage else { throw AnalysisError.imageUnavailable }
        return cgImage
    }

    static func renderRGBA(width: Int, height: Int, background: UInt8, draw: (CGContext) -> Void) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else { throw AnalysisError.imageUnavailable }
        let backgroundComponent = CGFloat(background) / 255
        context.setFillColor(
            red: backgroundComponent,
            green: backgroundComponent,
            blue: backgroundComponent,
            alpha: 1
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // CGContext writes the source CGImage's first scanline into the first
        // backing row. Flipping here mirrors the model input vertically while
        // the saved/displayed bounding box remains in the original coordinate space.
        draw(context)
        return pixels
    }

    static func yoloNCHW(rgba: [UInt8], width: Int, height: Int) throws -> [Float] {
        try normalizedPlanarRGB(
            rgba: rgba,
            width: width,
            height: height,
            maximum: [1, 1, 1, 1],
            minimum: [0, 0, 0, 0]
        )
    }

    static func ccipNCHW(rgba: [UInt8], width: Int, height: Int) throws -> [Float] {
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]
        let minimum = zip(mean, standardDeviation).map { -$0 / $1 }
        let maximum = zip(mean, standardDeviation).map { (1 - $0) / $1 }
        return try normalizedPlanarRGB(
            rgba: rgba,
            width: width,
            height: height,
            maximum: maximum + [1],
            minimum: minimum + [0]
        )
    }

    private static func normalizedPlanarRGB(
        rgba: [UInt8],
        width: Int,
        height: Int,
        maximum: [Float],
        minimum: [Float]
    ) throws -> [Float] {
        guard width > 0,
              height > 0,
              rgba.count == width * height * 4,
              maximum.count == 4,
              minimum.count == 4 else {
            throw AnalysisError.imageUnavailable
        }
        let plane = width * height
        var result = [Float](repeating: 0, count: plane * 3)
        try result.withUnsafeMutableBufferPointer { destination in
            try normalizedPlanarRGB(
                rgba: rgba,
                width: width,
                height: height,
                maximum: maximum,
                minimum: minimum,
                into: destination.baseAddress!
            )
        }
        return result
    }

    private static func normalizedPlanarRGB(
        rgba: [UInt8],
        width: Int,
        height: Int,
        maximum: [Float],
        minimum: [Float],
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        guard width > 0,
              height > 0,
              rgba.count == width * height * 4,
              maximum.count == 4,
              minimum.count == 4 else {
            throw AnalysisError.imageUnavailable
        }
        let plane = width * height
        var discardedAlpha = [Float](repeating: 0, count: plane)
        let error = rgba.withUnsafeBytes { sourceBytes in
            discardedAlpha.withUnsafeMutableBytes { alphaBytes in
                maximum.withUnsafeBufferPointer { maximumValues in
                    minimum.withUnsafeBufferPointer { minimumValues in
                        var source = vImage_Buffer(
                            data: UnsafeMutableRawPointer(mutating: sourceBytes.baseAddress!),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * 4
                        )
                        var red = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var green = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination.advanced(by: plane)),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var blue = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination.advanced(by: plane * 2)),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var alpha = vImage_Buffer(
                            data: alphaBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        // The source is RGBA. Mapping the ARGB converter's output arguments
                        // in byte order writes R, G, and B directly into the NCHW planes.
                        return vImageConvert_ARGB8888toPlanarF(
                            &source,
                            &red,
                            &green,
                            &blue,
                            &alpha,
                            maximumValues.baseAddress!,
                            minimumValues.baseAddress!,
                            vImage_Flags(kvImageNoFlags)
                        )
                    }
                }
            }
        }
        guard error == kvImageNoError else { throw AnalysisError.imageUnavailable }
    }
}
