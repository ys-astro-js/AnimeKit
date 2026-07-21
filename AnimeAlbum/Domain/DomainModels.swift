import CoreGraphics
import Foundation

enum AppConstants {
    static let maximumInitialAssets = 1_000
    static let analysisMaxPixelDimension: CGFloat = 2_048
    static let embeddingDimensions = 768
    static let detectorConfidence: Float = 0.368
    static let detectorIoU: Float = 0.7
    static let headPaddingRatio: CGFloat = 0.10
    static let ccipThreshold: Float = 0.17847511429108218
    static let opticsMaxEpsilon: Float = 0.1836453739562513
    static let opticsMinimumSamples = 5
    static let nearestCandidateCount = 5
    static let detectorRevision = "06604feee81983792a57c21081e539c0ae229833"
    static let ccipRevision = "eb2acdd29af1703388d3d0c04221add322bc9110"
    static let ccipModel = "ccip-caformer-24-randaug-pruned"
    static let ccipModelVersion = "\(ccipRevision)/\(ccipModel)"
    static let preprocessingVersion = "rgb-top-left-v2"
    static let modelVersion = "\(detectorRevision):\(ccipModelVersion):\(preprocessingVersion)"
}

enum ProcessingState: Int, Codable, Sendable {
    case pending
    case processing
    case processed
    case skippedCloudOnly
    case failed
}

struct PhotoAssetRecord: Identifiable, Hashable, Sendable {
    let id: String
    let modificationDate: Date?
    var state: ProcessingState
    var errorMessage: String?
}

struct NormalizedBox: Codable, Hashable, Sendable {
    var minX: Float
    var minY: Float
    var maxX: Float
    var maxY: Float

    var cgRect: CGRect {
        CGRect(x: CGFloat(minX), y: CGFloat(minY), width: CGFloat(maxX - minX), height: CGFloat(maxY - minY))
    }

    func padded(by ratio: CGFloat) -> NormalizedBox {
        let width = CGFloat(maxX - minX)
        let height = CGFloat(maxY - minY)
        return NormalizedBox(
            minX: Float(max(0, CGFloat(minX) - width * ratio)),
            minY: Float(max(0, CGFloat(minY) - height * ratio)),
            maxX: Float(min(1, CGFloat(maxX) + width * ratio)),
            maxY: Float(min(1, CGFloat(maxY) + height * ratio))
        )
    }
}

enum ImageGeometry {
    static func aspectFitRect(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else { return .zero }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let fittedSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (containerSize.width - fittedSize.width) / 2,
            y: (containerSize.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }

    static func displayedRect(for box: NormalizedBox, imageSize: CGSize, containerSize: CGSize) -> CGRect {
        let imageRect = aspectFitRect(imageSize: imageSize, containerSize: containerSize)
        return CGRect(
            x: imageRect.minX + CGFloat(box.minX) * imageRect.width,
            y: imageRect.minY + CGFloat(box.minY) * imageRect.height,
            width: CGFloat(box.maxX - box.minX) * imageRect.width,
            height: CGFloat(box.maxY - box.minY) * imageRect.height
        ).intersection(CGRect(origin: .zero, size: containerSize))
    }
}

struct HeadDetection: Identifiable, Hashable, Sendable {
    let id: UUID
    let assetIdentifier: String
    let box: NormalizedBox
    let confidence: Float
    var embedding: [Float]
    var characterID: UInt64?
    var unresolvedGroupID: UUID? = nil
}

struct CharacterRecord: Identifiable, Hashable, Sendable {
    var id: UInt64
    var label: String
    var representativeAssetIdentifier: String
    var representativeHeadID: UUID
    var mergedEmbedding: [Float]
    var albumIdentifier: String?
    var memberHeadIDs: [UUID]
}

struct CharacterCandidate: Sendable {
    let character: CharacterRecord
    let approximateScore: Float
    let exactDistance: Float
}

struct AnalysisProgress: Equatable, Sendable {
    var total = 0
    var processed = 0
    var skipped = 0
    var failed = 0
    var currentAssetIdentifier: String?

    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(processed + skipped + failed) / Double(total)
    }
}

struct AnalysisRunRecord: Identifiable, Equatable, Sendable {
    var id: UInt64 = 0
    var startedAt: Date
    var finishedAt: Date?
    var modelVersion: String
    var progress: AnalysisProgress
}

struct ClusterResult: Identifiable, Hashable, Sendable {
    let id: Int
    var label: String
    var headIDs: [UUID]
    var representativeHeadID: UUID
    var mergedEmbedding: [Float]
}

enum UnresolvedClustering {
    static func candidates(in heads: [HeadDetection]) -> [HeadDetection] {
        heads.filter {
            $0.characterID == nil
                && $0.embedding.count == AppConstants.embeddingDimensions
        }
    }
}

enum PhotoLibraryAccess: Equatable, Sendable {
    case notDetermined
    case full
    case limited
    case denied
}

enum InferenceBackend: String, Equatable, Sendable {
    case nativeCoreMLProgram
    case nativeCoreMLCPUAndGPU
    case coreMLProgram
    case coreMLNeuralNetwork
    case ccipFormula
    case cpu

    var displayName: String {
        switch self {
        case .nativeCoreMLProgram: "네이티브 Core ML · MLProgram · CPU+ANE"
        case .nativeCoreMLCPUAndGPU: "네이티브 Core ML · MLProgram · CPU+GPU"
        case .coreMLProgram: "Core ML · MLProgram · ANE 우선"
        case .coreMLNeuralNetwork: "Core ML · NeuralNetwork"
        case .ccipFormula: "CPU · CCIP 공식 거리 수식"
        case .cpu: "CPU"
        }
    }
}

struct InferenceRuntimeReport: Sendable {
    let detector: InferenceBackend
    let featureExtractor: InferenceBackend
    let metric: InferenceBackend
    let neuralEngineAvailable: Bool
}

struct ComputePlanOperatorSummary: Identifiable, Equatable, Sendable {
    var id: String { name }
    let name: String
    let operationCount: Int
    let costWeight: Double
}

struct ComputePlanDeviceSummary: Identifiable, Equatable, Sendable {
    var id: String { preferredDevice }
    let preferredDevice: String
    let supportedDevices: [String]
    let operationCount: Int
    let costWeight: Double
    let topOperators: [ComputePlanOperatorSummary]
}

struct ComputePlanReport: Identifiable, Equatable, Sendable {
    var id: String { modelName }
    let title: String
    let modelName: String
    let executionPath: String
    let operationCount: Int
    let constantOperationCount: Int
    let devices: [ComputePlanDeviceSummary]
    let note: String?
}

enum BenchmarkStage: String, CaseIterable, Identifiable, Sendable {
    case setup
    case imageLoading
    case detectionPreprocessing
    case detection
    case detectionPostprocessing
    case embeddingPreprocessing
    case embedding
    case clustering
    case pipelineOverhead

    var id: Self { self }

    var displayName: String {
        switch self {
        case .setup: "모델 및 데이터 준비"
        case .imageLoading: "원본 이미지 로딩"
        case .detectionPreprocessing: "바운딩 박스 전처리"
        case .detection: "바운딩 박스 추론"
        case .detectionPostprocessing: "바운딩 박스 후처리"
        case .embeddingPreprocessing: "임베딩 전처리"
        case .embedding: "임베딩 추출"
        case .clustering: "클러스터링"
        case .pipelineOverhead: "파이프라인 오버헤드"
        }
    }

    var displaysThroughput: Bool {
        switch self {
        case .setup, .pipelineOverhead: false
        default: true
        }
    }
}

struct BenchmarkProgress: Equatable, Sendable {
    var stage: BenchmarkStage?
    var label: String?
    var completed = 0
    var total = 0

    var displayName: String {
        label ?? stage?.displayName ?? "준비 중"
    }

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(completed) / Double(total), 0), 1)
    }
}

struct BenchmarkMeasurement: Identifiable, Equatable, Sendable {
    var id: BenchmarkStage { stage }
    let stage: BenchmarkStage
    let elapsedSeconds: TimeInterval
    let operationCount: Int

    var operationsPerSecond: Double {
        guard elapsedSeconds > 0 else { return 0 }
        return Double(operationCount) / elapsedSeconds
    }
}

struct BenchmarkResourceUsage: Equatable, Sendable {
    let averageCPUPercentage: Double?
    let peakCPUPercentage: Double?
    let initialResidentMemoryBytes: UInt64?
    let peakResidentMemoryBytes: UInt64?
    let finalResidentMemoryBytes: UInt64?
    let initialMetalAllocatedBytes: UInt64?
    let peakMetalAllocatedBytes: UInt64?
    let finalMetalAllocatedBytes: UInt64?
}

struct BenchmarkComputeUnitReport: Equatable, Sendable {
    let detector: String
    let embedding: String
}

struct BenchmarkReport: Equatable, Sendable {
    let imageCount: Int
    let detectionCount: Int
    let clusterCount: Int
    let computeUnits: BenchmarkComputeUnitReport
    let totalElapsedSeconds: TimeInterval
    let measurements: [BenchmarkMeasurement]
    let resourceUsage: BenchmarkResourceUsage

    var measuredStageSeconds: TimeInterval {
        measurements.reduce(0) { $0 + $1.elapsedSeconds }
    }

    var imagesPerSecond: Double {
        guard totalElapsedSeconds > 0 else { return 0 }
        return Double(imageCount) / totalElapsedSeconds
    }
}

enum AnalysisError: LocalizedError {
    case fullPhotoAccessRequired
    case neuralEngineUnavailable
    case neuralEngineModelUnavailable(String, String)
    case modelResourceMissing(String)
    case invalidModelOutput(String)
    case invalidEmbeddingDimension(Int)
    case imageUnavailable
    case noHeadsDetected

    var errorDescription: String? {
        switch self {
        case .fullPhotoAccessRequired: "전체 사진 접근 권한이 필요합니다."
        case .neuralEngineUnavailable:
            "Apple Neural Engine을 사용할 수 있는 실제 기기가 필요합니다. 시뮬레이터와 CPU 전용 실행은 지원하지 않습니다."
        case .neuralEngineModelUnavailable(let name, let reason):
            "\(name)을 Neural Engine용 단일 Core ML MLProgram으로 로드하지 못했습니다. CPU fallback은 비활성화되어 있습니다: \(reason)"
        case .modelResourceMissing(let name): "번들 모델을 찾을 수 없습니다: \(name)"
        case .invalidModelOutput(let message): "모델 출력이 올바르지 않습니다: \(message)"
        case .invalidEmbeddingDimension(let count): "임베딩 차원이 올바르지 않습니다: \(count)"
        case .imageUnavailable: "기기에 저장된 원본 이미지를 가져올 수 없습니다."
        case .noHeadsDetected: "캐릭터가 감지되지 않았습니다."
        }
    }
}
