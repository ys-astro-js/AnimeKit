@preconcurrency import CoreML
import Foundation
import onnxruntime_objc
import UIKit

actor ONNXInferenceEngine: InferenceEngine {
    private let detectorModel: MLModel
    private let featureRunner: ORTModelRunner
    private var detectorB1IsWarmed = false
    private var featureB1IsWarmed = false
    private let imageSize = 640
    private let featureSize = AppConstants.embeddingInputSize

    init(bundle: Bundle = .main) throws {
        guard MLComputeDevice.allComputeDevices.contains(where: { device in
            if case .neuralEngine = device { return true }
            return false
        }) else {
            throw AnalysisError.neuralEngineUnavailable
        }
        let environment = try ORTEnv(loggingLevel: .warning)
        let coreMLCacheDirectory = try Self.coreMLCacheDirectory(bundle: bundle)
        detectorModel = try Self.makeDetectorModel(bundle: bundle)
        featureRunner = try Self.makeSession(
            environment: environment,
            path: Self.modelURL(
                "tiny_gap_single_arcface_stage3x1_fp16",
                bundle: bundle
            ).path,
            coreMLCacheDirectory: coreMLCacheDirectory,
            requiresStaticInputShapes: false,
            computeUnits: "CPUAndGPU"
        )
    }

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        try Task.checkCancellation()
        let prepared = try autoreleasepool {
            try ImageTensorFactory.yoloPixelBuffer(image: image, size: imageSize)
        }
        try Task.checkCancellation()
        let output = try detectorOutput(pixelBuffer: prepared.pixelBuffer)
        let predictions = try decodeYOLO(
            values: output.values,
            shape: output.shape,
            transform: prepared.transform
        )
        let transform = prepared.transform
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

    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float] {
        try Task.checkCancellation()
        let input = ORTFloatTensorBuffer(count: 3 * featureSize * featureSize)
        try autoreleasepool {
            try ImageTensorFactory.embeddingTensor(
                image: image,
                normalizedBox: detection.box,
                size: featureSize,
                into: input.mutablePointer
            )
        }
        try Task.checkCancellation()
        return try await featureEmbedding(from: input)
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        guard !embeddings.isEmpty else {
            return DistanceMatrix(dimension: 0, values: [])
        }
        try validate(embeddings)
        let dimension = embeddings.count
        var values = [Float](repeating: 0, count: dimension * dimension)
        for row in 0..<dimension {
            for column in (row + 1)..<dimension {
                let distance = VectorMath.embeddingDistance(
                    embeddings[row],
                    embeddings[column]
                )
                values[row * dimension + column] = distance
                values[column * dimension + row] = distance
            }
        }
        return DistanceMatrix(dimension: dimension, values: values)
    }

    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float] {
        guard !candidates.isEmpty else { return [] }
        try validate([query] + candidates)
        return candidates.map {
            VectorMath.embeddingDistance(query, $0)
        }
    }

    func prepareModels() async throws {
        try Task.checkCancellation()
        if !detectorB1IsWarmed {
            let pixelBuffer = try ImageTensorFactory.blankYOLOPixelBuffer(size: imageSize)
            _ = try detectorOutput(pixelBuffer: pixelBuffer)
            detectorB1IsWarmed = true
        }

        try Task.checkCancellation()
        if !featureB1IsWarmed {
            _ = try await featureRunner.run(
                inputValues: [Float](
                    repeating: 0,
                    count: 3 * featureSize * featureSize
                ),
                inputShape: [1, 3, featureSize, featureSize],
                inputName: "input",
                outputNames: ["embedding"]
            )
            featureB1IsWarmed = true
        }
    }

    private func detectorOutput(pixelBuffer: CVPixelBuffer) throws -> ORTModelOutput {
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "image": MLFeatureValue(pixelBuffer: pixelBuffer),
        ])
        let outputs = try detectorModel.prediction(from: input)
        guard let multiArray = outputs.featureValue(for: "output0")?.multiArrayValue else {
            throw AnalysisError.invalidModelOutput("output0")
        }
        guard multiArray.dataType == .float32 else {
            throw AnalysisError.invalidModelOutput("Core ML detector data type")
        }
        let shape = multiArray.shape.map(\.intValue)
        guard shape.reduce(1, *) == multiArray.count else {
            throw AnalysisError.invalidModelOutput("Core ML detector shape \(shape)")
        }
        let values = Array(
            UnsafeBufferPointer(
                start: multiArray.dataPointer.assumingMemoryBound(to: Float.self),
                count: multiArray.count
            )
        )
        return ORTModelOutput(values: values, shape: shape)
    }

    private func featureEmbedding(from inputBuffer: ORTFloatTensorBuffer) async throws -> [Float] {
        let outputs = try await featureRunner.run(
            inputBuffer: inputBuffer,
            inputShape: [1, 3, featureSize, featureSize],
            inputName: "input",
            outputNames: ["embedding"]
        )
        guard let output = outputs["embedding"] else {
            throw AnalysisError.invalidModelOutput("Tiny-GAP output")
        }
        let embedding = output.values
        guard embedding.count == AppConstants.embeddingDimensions else {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        guard embedding.allSatisfy(\.isFinite) else {
            throw AnalysisError.invalidModelOutput("Tiny-GAP embedding values")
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

    private func validate(_ embeddings: [[Float]]) throws {
        for embedding in embeddings where embedding.count != AppConstants.embeddingDimensions {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        guard embeddings.allSatisfy({ $0.allSatisfy(\.isFinite) }) else {
            throw AnalysisError.invalidModelOutput("embedding distance input")
        }
    }

    private static func makeSession(
        environment: ORTEnv,
        path: String,
        coreMLCacheDirectory: URL,
        requiresStaticInputShapes: Bool,
        computeUnits: String = "CPUAndNeuralEngine"
    ) throws -> ORTModelRunner {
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
                "AnimeKit: %@ loaded as a full Core ML MLProgram on %@ with CPU EP fallback disabled",
                modelName,
                computeUnits
            )
            return ORTModelRunner(sessionBox: SendableORTSession(session))
        } catch {
            throw AnalysisError.neuralEngineModelUnavailable(modelName, error.localizedDescription)
        }
    }

    private static func makeDetectorModel(bundle: Bundle) throws -> MLModel {
        let modelName = "head_detect_v2.0_n_yv11"
        do {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .cpuAndNeuralEngine
            var optimizationHints = MLOptimizationHints()
            optimizationHints.specializationStrategy = .fastPrediction
            configuration.optimizationHints = optimizationHints
            let model = try MLModel(
                contentsOf: modelURL(modelName, extension: "mlmodelc", bundle: bundle),
                configuration: configuration
            )
            NSLog("AnimeKit: %@ loaded as a native Core ML MLProgram on CPU+Neural Engine", modelName)
            return model
        } catch {
            throw AnalysisError.coreMLModelUnavailable(
                modelName,
                error.localizedDescription
            )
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

    private static func modelURL(
        _ name: String,
        extension fileExtension: String = "onnx",
        bundle: Bundle
    ) throws -> URL {
        guard let url = bundle.url(forResource: name, withExtension: fileExtension) else {
            throw AnalysisError.modelResourceMissing(name)
        }
        return url
    }
}
