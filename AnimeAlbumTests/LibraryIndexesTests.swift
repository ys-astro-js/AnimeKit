import XCTest
@testable import AnimeAlbum

final class LibraryIndexesTests: XCTestCase {
    func testSnapshotIndexesAreBuiltFromOneConsistentInput() {
        let firstCharacterHead = HeadDetection(
            id: UUID(),
            assetIdentifier: "shared-asset",
            box: NormalizedBox(minX: 0, minY: 0, maxX: 0.5, maxY: 1),
            confidence: 1,
            embedding: basisEmbedding(at: 0),
            characterID: 1
        )
        let secondCharacterHead = HeadDetection(
            id: UUID(),
            assetIdentifier: "shared-asset",
            box: NormalizedBox(minX: 0.5, minY: 0, maxX: 1, maxY: 1),
            confidence: 1,
            embedding: basisEmbedding(at: 1),
            characterID: 1
        )
        let unresolvedHead = HeadDetection(
            id: UUID(),
            assetIdentifier: "unresolved-asset",
            box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
            confidence: 1,
            embedding: basisEmbedding(at: 2),
            characterID: nil
        )
        let character = CharacterRecord(
            id: 1,
            label: "Character",
            representativeAssetIdentifier: "shared-asset",
            representativeHeadID: firstCharacterHead.id,
            mergedEmbedding: basisEmbedding(at: 0),
            albumIdentifier: nil,
            memberHeadIDs: [firstCharacterHead.id, secondCharacterHead.id]
        )

        let indexes = LibraryIndexes(
            heads: [firstCharacterHead, secondCharacterHead, unresolvedHead],
            characters: [character]
        )

        XCTAssertEqual(indexes.headsByID.count, 3)
        XCTAssertEqual(indexes.unresolvedHeads.map(\.id), [unresolvedHead.id])
        XCTAssertEqual(indexes.headsByCharacterID[1]?.count, 2)
        XCTAssertEqual(indexes.assetsByCharacterID[1]?.map(\.assetIdentifier), ["shared-asset"])
        XCTAssertEqual(indexes.characterImageCounts[1], 1)
        XCTAssertEqual(indexes.characterLabelsByID, [1: "Character"])
        XCTAssertEqual(indexes.headsByAssetIdentifier["shared-asset"]?.count, 2)
    }
}
