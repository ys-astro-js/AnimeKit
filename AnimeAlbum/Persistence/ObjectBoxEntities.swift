import Foundation
import ObjectBox

// objectbox: entity
final class PhotoAssetEntity {
    var id: Id = 0
    // objectbox: unique
    var assetIdentifier: String = ""
    var modificationTimestamp: Double = 0
    var stateRaw: Int = ProcessingState.pending.rawValue
    var errorMessage: String?
    var modelVersion: String = ""

    required init() {}
}

// objectbox: entity
final class DetectedHeadEntity {
    var id: Id = 0
    // objectbox: unique
    var uuid: String = ""
    // objectbox: index
    var assetIdentifier: String = ""
    var minX: Float = 0
    var minY: Float = 0
    var maxX: Float = 0
    var maxY: Float = 0
    var confidence: Float = 0
    var embedding: [Float]?
    var characterID: UInt64 = 0
    var unresolvedGroupUUID: String?

    required init() {}
}

// objectbox: entity
final class CharacterEntity {
    var id: Id = 0
    var label: String = ""
    var representativeAssetIdentifier: String = ""
    var representativeHeadUUID: String = ""
    var albumIdentifier: String?
    // objectbox:hnswIndex: dimensions=768, neighborsPerNode=30, indexingSearchCount=200, distanceType="cosine", vectorCacheHintSizeKB=16384
    var mergedEmbedding: [Float]?

    required init() {}
}

// objectbox: entity
final class AnalysisRunEntity {
    var id: Id = 0
    var startedTimestamp: Double = 0
    var finishedTimestamp: Double = 0
    var detectorRevision: String = ""
    var ccipRevision: String = ""
    var preprocessingVersion: String = ""
    var total: Int = 0
    var processed: Int = 0
    var skipped: Int = 0
    var failed: Int = 0
    var currentAssetIdentifier: String?

    required init() {}
}
