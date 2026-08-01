import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

@MainActor
final class DomainModelTests: XCTestCase {
    func testNormalizedBoxPaddingClampsToImage() {
        let box = NormalizedBox(minX: 0.02, minY: 0.02, maxX: 0.5, maxY: 0.5).padded(by: 0.1)
        XCTAssertEqual(box.minX, 0)
        XCTAssertEqual(box.minY, 0)
        XCTAssertGreaterThan(box.maxX, 0.5)
    }

    func testConstantsMatchPinnedModelContract() {
        XCTAssertEqual(AppConstants.embeddingDimensions, 768)
        XCTAssertEqual(AppConstants.detectorConfidence, 0.368)
        XCTAssertEqual(AppConstants.ccipThreshold, 0.1784751, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMaxEpsilon, 0.1836454, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMinimumSamples, 5)
    }

    func testDuplicateCharacterRegistrationRequestsExistingAlbum() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let character = makeCharacter(
            id: 7,
            label: "Existing",
            embeddingIndex: 0
        )
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: try ObjectBoxCharacterRepository(directory: directory),
            photos: DeletedAssetTestPhotoLibrary(existingIdentifiers: [])
        )
        store.characters = [character]
        store.errorMessage = "이전 오류"

        let didRegister = await store.registerCharacter(
            headIDs: [],
            label: "  EXISTING  "
        )

        XCTAssertFalse(didRegister)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(
            store.characterAlbumNavigationRequest?.characterID,
            character.id
        )
    }

    func testUnresolvedClusteringOnlyUsesUnassignedCompleteEmbeddings() {
        let unresolvedID = UUID()
        let heads = [
            HeadDetection(
                id: unresolvedID,
                assetIdentifier: "unresolved",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: nil
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "registered",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: 1
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "incomplete",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [],
                characterID: nil
            ),
        ]

        let candidates = UnresolvedClustering.candidates(in: heads)

        XCTAssertEqual(candidates.map(\.id), [unresolvedID])
    }

    func testUnresolvedClusterMatchesNearestCharacterWithinThreshold() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Match", embeddingIndex: 0),
        ]

        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            among: characters
        )

        XCTAssertEqual(match?.characterID, 2)
        XCTAssertEqual(match?.matchPercentage, 100)
    }

    func testUnresolvedClusterRejectsCharacterOutsideThreshold() {
        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            among: [
                makeCharacter(id: 1, label: "Far", embeddingIndex: 1)
            ]
        )

        XCTAssertNil(match)
    }

    func testUnresolvedClustersGroupByMatchingCharacter() {
        let first = makeCluster(id: 0, matching: 10)
        let unmatched = makeCluster(id: 1)
        let second = makeCluster(id: 2, matching: 10)
        let different = makeCluster(id: 3, matching: 20)

        let groups = UnresolvedClustering.groupsByCharacterMatch(
            in: [first, unmatched, second, different]
        )

        XCTAssertEqual(groups.map { $0.map(\.id) }, [[0, 2], [1], [3]])
    }

    func testManuallySeparatedClusterIsNotAutomaticallyMergedBySuggestion() {
        let first = makeCluster(id: 0, matching: 10)
        let separated = makeCluster(id: 1, matching: 10)
        let second = makeCluster(id: 2, matching: 10)

        let groups = UnresolvedClustering.groupsByCharacterMatch(
            in: [first, separated, second],
            manuallyGroupedHeadIDs: Set(separated.headIDs)
        )

        XCTAssertEqual(groups.map { $0.map(\.id) }, [[0, 2], [1]])
    }

    func testUnresolvedClusterSuggestionsSortFirstAndOrdersOthersBySimilarity() {
        var nearFirst = basisEmbedding(at: 0)
        nearFirst[1] = 0.1
        var nearSecond = basisEmbedding(at: 2)
        nearSecond[3] = 0.1
        let clusters = [
            makeCluster(id: 0, embedding: basisEmbedding(at: 0)),
            makeCluster(id: 1, embedding: basisEmbedding(at: 2)),
            makeCluster(id: 2, embedding: nearFirst),
            makeCluster(id: 3, embedding: nearSecond),
            makeCluster(id: 4, matching: 10),
        ]

        let sorted = UnresolvedClustering.suggestionsFirstBySimilarity(
            clusters
        )

        XCTAssertEqual(sorted.map(\.id), [4, 0, 2, 1, 3])
    }

    func testCharacterListSorterSortsAlphabetically() {
        let characters = [
            makeCharacter(id: 1, label: "Charlie", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
            makeCharacter(id: 3, label: "Bravo", embeddingIndex: 2),
        ]

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .alphabetical,
            referenceEmbedding: []
        )

        XCTAssertEqual(sorted.map(\.id), [2, 3, 1])
    }

    func testCharacterListSorterSortsBySimilarityThenAlphabetically() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 3, label: "Alpha", embeddingIndex: 0),
        ]
        let referenceEmbedding = basisEmbedding(at: 0)

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .similarity,
            referenceEmbedding: referenceEmbedding
        )

        XCTAssertEqual(sorted.map(\.id), [3, 2, 1])
    }

    func testCharacterListRankingsReuseSimilarityForDisplay() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 3, label: "Alpha", embeddingIndex: 0),
        ]

        let rankings = CharacterListSorter.rankings(
            characters,
            by: .similarity,
            referenceEmbedding: basisEmbedding(at: 0)
        )

        XCTAssertEqual(rankings.map(\.id), [3, 2, 1])
        XCTAssertEqual(rankings.map(\.matchPercentage), [100, 100, 50])
    }

    func testCharacterListSorterFallsBackToAlphabeticalWithoutReferenceEmbedding() {
        let characters = [
            makeCharacter(id: 1, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
        ]

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .similarity,
            referenceEmbedding: []
        )

        XCTAssertEqual(sorted.map(\.id), [2, 1])
    }

    func testCharacterMatchPercentageUsesCCIPSimilarityScale() {
        let reference = basisEmbedding(at: 0)

        XCTAssertEqual(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: reference,
                candidateEmbedding: reference
            ),
            100
        )
        XCTAssertEqual(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: reference,
                candidateEmbedding: basisEmbedding(at: 1)
            ),
            50
        )
    }

    func testCharacterMatchPercentageRejectsInvalidEmbedding() {
        XCTAssertNil(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: [],
                candidateEmbedding: basisEmbedding(at: 0)
            )
        )
    }
}
