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
final class PhotoSyncCursorEntity {
    var id: Id = 0
    var creationTimestamp: Double = 0
    var processedIdentifiersAtTimestamp: String?

    required init() {}
}

// objectbox: entity
final class DuplicateImageEntity {
    var id: Id = 0
    // objectbox: index
    var groupIdentifier: String = ""
    // objectbox: index
    var assetIdentifier: String = ""
    var groupPosition: Int = 0
    var assetPosition: Int = 0
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var format: String = ""
    var creationTimestamp: Double = 0
    var hasCreationDate: Bool = false
    var minimumSimilarity: Float = 0
    var detectorVersion: String = ""

    required init() {}
}

// objectbox: entity
final class DuplicateImageHashEntity {
    var id: Id = 0
    // objectbox: unique
    var assetIdentifier: String = ""
    var hashWord0: Int64 = 0
    var hashWord1: Int64 = 0
    var hashWord2: Int64 = 0
    var hashWord3: Int64 = 0
    var quality: Int = 0
    var sourceModificationTimestamp: Double = 0
    var hasSourceModificationDate: Bool = false
    var detectorVersion: String = ""

    required init() {}
}

// objectbox: entity
final class UnresolvedClusterEntity {
    var id: Id = 0
    var clusterID: Int = 0
    var position: Int = 0
    var label: String = ""
    var headUUIDs: String = ""
    var representativeHeadUUID: String = ""
    var mergedEmbedding: [Float]?
    var matchedCharacterID: UInt64 = 0
    var matchPercentage: Int = 0
    var persistenceVersion: String = ""

    required init() {}
}
