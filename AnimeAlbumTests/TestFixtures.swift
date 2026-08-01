import Foundation
@testable import AnimeAlbum

func makeCharacter(
    id: UInt64,
    label: String,
    embeddingIndex: Int
) -> CharacterRecord {
    CharacterRecord(
        id: id,
        label: label,
        representativeAssetIdentifier: "asset-\(id)",
        representativeHeadID: UUID(),
        mergedEmbedding: basisEmbedding(at: embeddingIndex),
        albumIdentifier: nil,
        memberHeadIDs: []
    )
}

func makeCluster(
    id: Int,
    matching characterID: UInt64? = nil,
    embedding: [Float]? = nil
) -> ClusterResult {
    ClusterResult(
        id: id,
        label: "",
        headIDs: [UUID()],
        representativeHeadID: UUID(),
        mergedEmbedding: embedding ?? basisEmbedding(at: 0),
        characterMatch: characterID.map {
            ClusterCharacterMatch(
                characterID: $0,
                matchPercentage: 100
            )
        }
    )
}

func basisEmbedding(at index: Int) -> [Float] {
    var embedding = [Float](
        repeating: 0,
        count: AppConstants.embeddingDimensions
    )
    embedding[index] = 1
    return embedding
}

func makeHead(
    assetIdentifier: String,
    embedding: [Float]
) -> HeadDetection {
    HeadDetection(
        id: UUID(),
        assetIdentifier: assetIdentifier,
        box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
        confidence: 1,
        embedding: embedding
    )
}

func makeAssetDetails(
    assetIdentifier: String,
    pixelWidth: Int,
    pixelHeight: Int
) -> PhotoAssetDetails {
    PhotoAssetDetails(
        assetIdentifier: assetIdentifier,
        pixelWidth: pixelWidth,
        pixelHeight: pixelHeight,
        format: "PNG",
        creationDate: nil
    )
}
