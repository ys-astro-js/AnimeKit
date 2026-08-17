import CoreGraphics
import Foundation

enum AppConstants {
    static let analysisMaxPixelDimension: CGFloat = 2_048
    static let embeddingDimensions = 768
    static let embeddingInputSize = 256
    static let detectorConfidence: Float = 0.365
    static let detectorIoU: Float = 0.7
    static let headPaddingRatio: CGFloat = 0.125
    static let headToHeadThreshold: Float = 0.3150740862
    static let headToCharacterMergedThreshold: Float = 0.2907310724
    static let clusterMergedToCharacterMergedThreshold: Float = 0.2862105966
    static let opticsMaxEpsilon: Float = 0.3210796118
    static let opticsMinimumSamples = 4
    static let opticsMinimumClusterSize = 2
    static let opticsXi: Float = 0.01
    static let nearestCandidateCount = 5
    static let detectorRevision = "06604feee81983792a57c21081e539c0ae229833"
    static let embeddingRevision = "39c7bb32f83c11bbb13cb23058f8852a4dac88ed"
    static let embeddingModel = "tiny-gap-single-arcface-stage3x1"
    static let embeddingModelVersion = "\(embeddingRevision)/\(embeddingModel)"
    static let preprocessingVersion = "rgb-top-left-dinov3-256-head-1.25-v1"
    static let modelVersion = "\(detectorRevision):\(embeddingModelVersion):\(preprocessingVersion)"
}

struct DistanceMatrix: Sendable {
    let dimension: Int
    private let values: [Float]

    init(dimension: Int, values: [Float]) {
        precondition(dimension >= 0)
        precondition(values.count == dimension * dimension)
        self.dimension = dimension
        self.values = values
    }

    init(_ rows: [[Float]]) {
        let dimension = rows.count
        precondition(rows.allSatisfy { $0.count == dimension })
        self.init(dimension: dimension, values: rows.flatMap { $0 })
    }

    subscript(row: Int, column: Int) -> Float {
        values[row * dimension + column]
    }

    func row(_ row: Int) -> ArraySlice<Float> {
        let start = row * dimension
        return values[start..<(start + dimension)]
    }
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
    let creationDate: Date?
    let modificationDate: Date?
    var state: ProcessingState
    var errorMessage: String?

    init(
        id: String,
        creationDate: Date? = nil,
        modificationDate: Date?,
        state: ProcessingState,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.state = state
        self.errorMessage = errorMessage
    }
}

struct PhotoAssetDetails: Identifiable, Hashable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let pixelWidth: Int
    let pixelHeight: Int
    let format: String
    let creationDate: Date?

    var pixelCount: Int {
        pixelWidth * pixelHeight
    }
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
    enum ScalingMode {
        case fit
        case fill
    }

    static func scaledRect(
        imageSize: CGSize,
        containerSize: CGSize,
        mode: ScalingMode = .fit
    ) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else { return .zero }
        let widthScale = containerSize.width / imageSize.width
        let heightScale = containerSize.height / imageSize.height
        let scale = switch mode {
        case .fit:
            min(widthScale, heightScale)
        case .fill:
            max(widthScale, heightScale)
        }
        let fittedSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (containerSize.width - fittedSize.width) / 2,
            y: (containerSize.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }

    static func displayedRect(
        for box: NormalizedBox,
        imageSize: CGSize,
        containerSize: CGSize,
        mode: ScalingMode = .fit
    ) -> CGRect {
        let imageRect = scaledRect(
            imageSize: imageSize,
            containerSize: containerSize,
            mode: mode
        )
        return displayedRect(for: box, in: imageRect)
    }

    static func displayedRect(
        for box: NormalizedBox,
        in imageRect: CGRect
    ) -> CGRect {
        return CGRect(
            x: imageRect.minX + CGFloat(box.minX) * imageRect.width,
            y: imageRect.minY + CGFloat(box.minY) * imageRect.height,
            width: CGFloat(box.maxX - box.minX) * imageRect.width,
            height: CGFloat(box.maxY - box.minY) * imageRect.height
        )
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

struct AnalysisProgress: Equatable, Sendable {
    var total = 0
    var processed = 0
    var skipped = 0
    var failed = 0
    var currentAssetIdentifier: String?

    var completedCount: Int {
        processed + skipped + failed
    }

    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(completedCount) / Double(total)
    }
}

enum AnalysisPhase: Equatable, Sendable {
    case preparing
    case organizing
    case completed

    var isComplete: Bool {
        self == .completed
    }
}

enum PhotoLibraryAccess: Equatable, Sendable {
    case notDetermined
    case full
    case limited
    case denied
}

struct PersistenceSnapshot: Sendable {
    let characters: [CharacterRecord]
    let heads: [HeadDetection]
    let photos: [PhotoAssetRecord]
    let duplicateImageGroups: [DuplicateImageGroup]
    let unresolvedClusters: [ClusterResult]
}

struct PhotoAnalysisUpdate: Sendable {
    let photo: PhotoAssetRecord
    let heads: [HeadDetection]
}

enum AnalysisError: LocalizedError {
    case fullPhotoAccessRequired
    case neuralEngineUnavailable
    case coreMLModelUnavailable(String, String)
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
        case .coreMLModelUnavailable(let name, let reason):
            "\(name) Core ML 모델을 로드하지 못했습니다: \(reason)"
        case .neuralEngineModelUnavailable(let name, let reason):
            "\(name)을 Neural Engine용 단일 Core ML MLProgram으로 로드하지 못했습니다. CPU fallback은 비활성화되어 있습니다: \(reason)"
        case .modelResourceMissing(let name): "번들 모델을 찾을 수 없습니다: \(name)"
        case .invalidModelOutput(let message): "모델 출력이 올바르지 않습니다: \(message)"
        case .invalidEmbeddingDimension(let count): "사진 특징 정보를 읽을 수 없습니다: \(count)"
        case .imageUnavailable: "기기에 저장된 원본 이미지를 가져올 수 없습니다."
        case .noHeadsDetected: "캐릭터가 감지되지 않았습니다."
        }
    }
}
