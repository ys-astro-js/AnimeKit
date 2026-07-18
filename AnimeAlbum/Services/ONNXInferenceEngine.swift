import Accelerate
import CoreML
import Foundation
import onnxruntime_objc
import UIKit

actor ONNXInferenceEngine: InferenceEngine {
    private let detectorSession: ORTSession
    private let featureSession: ORTSession
    private let metricSession: ORTSession
    private let detectorBackend: InferenceBackend
    private let featureBackend: InferenceBackend
    private let metricBackend: InferenceBackend
    private let imageSize = 640
    private let featureSize = 384

    init(bundle: Bundle = .main) throws {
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
        detectorSession = detector.session
        detectorBackend = detector.backend
        let feature = try Self.makeSession(
            environment: environment,
            path: Self.modelURL("ccip_caformer_24_feat", bundle: bundle).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: true,
            computeUnits: "CPUAndGPU"
        )
        featureSession = feature.session
        featureBackend = feature.backend
        let metric = try Self.makeSession(
            environment: environment,
            path: Self.modelURL("ccip_caformer_24_metrics", bundle: bundle).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: false
        )
        metricSession = metric.session
        metricBackend = metric.backend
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

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        try autoreleasepool {
            let prepared = try ImageTensorFactory.yoloTensor(image: image, size: imageSize)
            let input = try Self.ortValue(prepared.tensor, shape: [1, 3, imageSize, imageSize])
            let outputs = try detectorSession.run(withInputs: ["images": input], outputNames: ["output0"], runOptions: nil)
            guard let output = outputs["output0"] else { throw AnalysisError.invalidModelOutput("output0") }
            let shape = try output.tensorTypeAndShapeInfo().shape.map(\.intValue)
            let predictions = try decodeYOLO(values: Self.floatArray(output), shape: shape, transform: prepared.transform)
            return YOLOPostprocessor.nonMaximumSuppression(predictions).compactMap { prediction in
                let corners = prediction.corners
                let minX = max(0, corners.0 / Float(prepared.transform.originalWidth))
                let minY = max(0, corners.1 / Float(prepared.transform.originalHeight))
                let maxX = min(1, corners.2 / Float(prepared.transform.originalWidth))
                let maxY = min(1, corners.3 / Float(prepared.transform.originalHeight))
                guard maxX > minX, maxY > minY else { return nil }
                let box = NormalizedBox(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
                    .padded(by: AppConstants.headPaddingRatio)
                return HeadDetection(id: UUID(), assetIdentifier: "", box: box, confidence: prediction.confidence, embedding: [])
            }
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
        try autoreleasepool {
            try featureEmbedding(from: input)
        }
    }

    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float] {
        try autoreleasepool {
            let tensor = try ImageTensorFactory.ccipTensor(image: image, normalizedBox: detection.box, size: featureSize)
            return try featureEmbedding(from: tensor)
        }
    }

    func pairwiseDistances(for embeddings: [[Float]]) async throws -> [[Float]] {
        guard !embeddings.isEmpty else { return [] }
        return try autoreleasepool {
            let input = try Self.ortValue(validateAndFlatten(embeddings), shape: [embeddings.count, AppConstants.embeddingDimensions])
            let outputs = try metricSession.run(withInputs: ["input": input], outputNames: ["output"], runOptions: nil)
            guard let output = outputs["output"] else { throw AnalysisError.invalidModelOutput("CCIP metric output") }
            let values = try Self.floatArray(output)
            guard values.count == embeddings.count * embeddings.count else { throw AnalysisError.invalidModelOutput("CCIP 거리 행렬") }
            return stride(from: 0, to: values.count, by: embeddings.count).map { Array(values[$0..<($0 + embeddings.count)]) }
        }
    }

    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float] {
        guard !candidates.isEmpty else { return [] }
        let matrix = try await pairwiseDistances(for: [query] + candidates)
        return Array(matrix[0].dropFirst())
    }

    private func featureEmbedding(from inputTensor: [Float]) throws -> [Float] {
        let input = try Self.ortValue(inputTensor, shape: [1, 3, featureSize, featureSize])
        let outputs = try featureSession.run(withInputs: ["input": input], outputNames: ["output"], runOptions: nil)
        guard let output = outputs["output"] else { throw AnalysisError.invalidModelOutput("CCIP output") }
        let embedding = try Self.floatArray(output)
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
        let session: ORTSession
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
            return SessionSetup(session: session, backend: .coreMLProgram)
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

    private static func ortValue(_ values: [Float], shape: [Int]) throws -> ORTValue {
        let data = values.withUnsafeBufferPointer { pointer in
            NSMutableData(bytes: pointer.baseAddress, length: pointer.count * MemoryLayout<Float>.stride)
        }
        return try ORTValue(tensorData: data, elementType: .float, shape: shape.map { NSNumber(value: $0) })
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
        let tensor = try yoloNCHW(rgba: rgba, width: size, height: size)
        return (tensor, LetterboxTransform(scale: scale, padX: Float(padX), padY: Float(padY), originalWidth: originalWidth, originalHeight: originalHeight))
    }

    static func ccipTensor(image: UIImage, normalizedBox: NormalizedBox, size: Int) throws -> [Float] {
        let crop = try croppedImage(image: image, normalizedBox: normalizedBox)
        return try ccipTensor(croppedImage: crop, size: size)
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
        let crop = try normalizedCGImage(croppedImage)
        let rgba = try renderRGBA(width: size, height: size, background: 0) { context in
            context.interpolationQuality = .medium
            context.draw(crop, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return try ccipNCHW(rgba: rgba, width: size, height: size)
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
        var discardedAlpha = [Float](repeating: 0, count: plane)
        let error = rgba.withUnsafeBytes { sourceBytes in
            result.withUnsafeMutableBytes { resultBytes in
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
                                data: resultBytes.baseAddress!,
                                height: vImagePixelCount(height),
                                width: vImagePixelCount(width),
                                rowBytes: width * MemoryLayout<Float>.stride
                            )
                            var green = vImage_Buffer(
                                data: resultBytes.baseAddress!.advanced(by: plane * MemoryLayout<Float>.stride),
                                height: vImagePixelCount(height),
                                width: vImagePixelCount(width),
                                rowBytes: width * MemoryLayout<Float>.stride
                            )
                            var blue = vImage_Buffer(
                                data: resultBytes.baseAddress!.advanced(by: plane * 2 * MemoryLayout<Float>.stride),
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
        }
        guard error == kvImageNoError else { throw AnalysisError.imageUnavailable }
        return result
    }
}
