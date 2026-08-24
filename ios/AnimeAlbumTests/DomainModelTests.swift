import CoreGraphics
import UIKit
import XCTest
@testable import AnimeKit

@MainActor
final class DomainModelTests: XCTestCase {
    func testAnalysisStatusTitleUsesCurrentAnalysisReviewResult() {
        XCTAssertEqual(
            AnalysisPhase.completed.statusTitle(hasNewReviewItems: true),
            "검토 필요"
        )
        XCTAssertEqual(
            AnalysisPhase.completed.statusTitle(hasNewReviewItems: false),
            "정리 완료"
        )
        XCTAssertEqual(
            AnalysisPhase.organizing.statusTitle(hasNewReviewItems: true),
            "정리 중"
        )
    }

    func testReassignHeadsDistinguishesChangeFromNoOp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = try await makeDuplicateRegistrationContext(
            directory: directory,
            failsAddingAssets: false
        )

        let changed = await context.store.reassignHeads(
            [context.headID],
            to: context.characterID
        )
        let unchanged = await context.store.reassignHeads(
            [context.headID],
            to: context.characterID
        )

        XCTAssertEqual(changed, .changed([context.headID]))
        XCTAssertEqual(unchanged, .unchanged)
    }

    func testAssignmentRemovalPlanRemovesEveryAffectedItem() throws {
        let firstHeadID = UUID()
        let secondHeadID = UUID()
        let firstItemID = UUID()
        let secondItemID = UUID()
        let changedHeadIDs: Set<UUID> = [firstHeadID, secondHeadID]
        let items = [
            makePhotoBrowserItem(
                id: firstItemID,
                actionIDs: changedHeadIDs
            ),
            makePhotoBrowserItem(
                id: secondItemID,
                actionIDs: changedHeadIDs
            ),
        ]

        let plan = try XCTUnwrap(
            PhotoBrowserItemRemovalPlan.assignment(
                items: items,
                changedHeadIDs: changedHeadIDs,
                currentItemID: firstItemID
            )
        )

        XCTAssertEqual(plan.removedIndices, IndexSet(integersIn: 0..<2))
        XCTAssertEqual(plan.removedItemIDs, [firstItemID, secondItemID])
        XCTAssertNil(plan.targetItem)
        XCTAssertEqual(plan.targetIndex, 0)
    }

    func testAnalysisStatusPhotoBrowserGroupsActionsByAsset() throws {
        let firstHead = makeHead(
            assetIdentifier: "shared",
            embedding: basisEmbedding(at: 0)
        )
        let selectedHead = makeHead(
            assetIdentifier: "shared",
            embedding: basisEmbedding(at: 0)
        )
        let otherHead = makeHead(
            assetIdentifier: "other",
            embedding: basisEmbedding(at: 0)
        )
        let group = CharacterReviewGroup(
            character: makeCharacter(
                id: 1,
                label: "Character",
                embeddingIndex: 0
            ),
            heads: [firstHead, selectedHead, otherHead]
        )

        let items = AnalysisStatusPhotoBrowserItems.make(
            group: group,
            initialHeadID: selectedHead.id
        )

        XCTAssertEqual(items.count, 2)
        let sharedItem = try XCTUnwrap(
            items.first { $0.assetIdentifier == "shared" }
        )
        XCTAssertEqual(sharedItem.id, selectedHead.id)
        XCTAssertEqual(sharedItem.actionIDs, [firstHead.id, selectedHead.id])
        XCTAssertEqual(
            Set(sharedItem.annotationHeads.map(\.id)),
            [firstHead.id, selectedHead.id]
        )
    }

    func testAnalysisReviewSnapshotLimitsClusterMembersToCurrentResults() {
        let previousHead = makeHead(
            assetIdentifier: "previous",
            embedding: basisEmbedding(at: 0)
        )
        let currentHead = makeHead(
            assetIdentifier: "current",
            embedding: basisEmbedding(at: 0)
        )
        let cluster = ClusterResult(
            id: 1,
            label: "",
            headIDs: [previousHead.id, currentHead.id],
            representativeHeadID: previousHead.id,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let snapshot = AnalysisReviewSnapshotBuilder.make(
            input: AnalysisReviewSnapshotInput(
                results: [
                    LiveAssetClassificationResult(
                        assetIdentifier: currentHead.assetIdentifier,
                        heads: [currentHead],
                        classifications: []
                    ),
                ],
                currentAssetIdentifier: nil,
                currentHeads: [],
                currentClassifications: [],
                headsByID: [
                    previousHead.id: previousHead,
                    currentHead.id: currentHead,
                ],
                characterLabelsByID: [:],
                unresolvedClusters: [cluster],
                characters: [],
                assetAspectRatiosByIdentifier: [:]
            )
        )

        XCTAssertEqual(snapshot.unresolvedGroups.count, 1)
        XCTAssertEqual(snapshot.unresolvedGroups[0].members, [currentHead])
        XCTAssertEqual(snapshot.unresolvedGroups[0].representative, currentHead)
        XCTAssertEqual(
            snapshot.unresolvedGroups[0].assignmentHeadIDs,
            [previousHead.id, currentHead.id]
        )
    }

    func testAnalysisReviewSnapshotPreservesPhotoAspectRatios() {
        let identifiers = [
            "portrait",
            "landscape",
            "square",
            "panorama",
            "missing",
        ]
        let expectedAspectRatios: [String: CGFloat] = [
            "portrait": AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 3,
                pixelHeight: 4
            ),
            "landscape": AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 4,
                pixelHeight: 3
            ),
            "square": AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 1,
                pixelHeight: 1
            ),
            "panorama": AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 32,
                pixelHeight: 9
            ),
        ]
        let snapshot = AnalysisReviewSnapshotBuilder.make(
            input: AnalysisReviewSnapshotInput(
                results: identifiers.map {
                    LiveAssetClassificationResult(
                        assetIdentifier: $0,
                        heads: [],
                        classifications: []
                    )
                },
                currentAssetIdentifier: nil,
                currentHeads: [],
                currentClassifications: [],
                headsByID: [:],
                characterLabelsByID: [:],
                unresolvedClusters: [],
                characters: [],
                assetAspectRatiosByIdentifier: expectedAspectRatios
            )
        )

        XCTAssertEqual(
            snapshot.cards.map(\.aspectRatio),
            [3.0 / 4.0, 4.0 / 3.0, 1, 32.0 / 9.0, 1]
        )
    }

    func testAnalysisCarouselLayoutFitsWideCardsAndKeepsNeighborPeek() {
        XCTAssertEqual(
            AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 0,
                pixelHeight: 100
            ),
            1
        )
        XCTAssertEqual(
            AnalysisCarouselLayout.aspectRatio(
                pixelWidth: 100,
                pixelHeight: 0
            ),
            1
        )
        let parentContentWidth: CGFloat = 361
        let maximumCardWidth = AnalysisCarouselLayout.maximumCardWidth(
            parentContentWidth: parentContentWidth
        )
        let viewportWidth = parentContentWidth
            + (AnalysisCarouselLayout.horizontalMargin * 2)
        XCTAssertEqual(maximumCardWidth, 345)
        XCTAssertEqual(
            AnalysisCarouselLayout.horizontalMargin
                + maximumCardWidth
                + AnalysisCarouselLayout.itemSpacing
                + AnalysisCarouselLayout.neighborPeek,
            viewportWidth
        )

        let panoramaSize = AnalysisCarouselLayout.cardSize(
            aspectRatio: 32.0 / 9.0,
            maximumWidth: maximumCardWidth
        )
        XCTAssertEqual(panoramaSize.width, maximumCardWidth)
        XCTAssertEqual(
            panoramaSize.height,
            AnalysisCarouselLayout.cardHeight
        )

        let portraitSize = AnalysisCarouselLayout.cardSize(
            aspectRatio: 3.0 / 4.0,
            maximumWidth: maximumCardWidth
        )
        XCTAssertEqual(portraitSize.width, 210)
        XCTAssertEqual(portraitSize.height, 280)
    }

    func testAnalysisReviewSnapshotOrdersClusterMembersFarthestFromCenter() {
        let nearHead = makeHead(
            assetIdentifier: "near",
            embedding: basisEmbedding(at: 0)
        )
        let firstEquidistantHead = makeHead(
            assetIdentifier: "first-equidistant",
            embedding: basisEmbedding(at: 1)
        )
        let farHead = makeHead(
            assetIdentifier: "far",
            embedding: basisEmbedding(at: 0).map { -$0 }
        )
        let secondEquidistantHead = makeHead(
            assetIdentifier: "second-equidistant",
            embedding: basisEmbedding(at: 2)
        )
        let heads = [
            nearHead,
            firstEquidistantHead,
            farHead,
            secondEquidistantHead,
        ]
        let cluster = ClusterResult(
            id: 1,
            label: "",
            headIDs: heads.map(\.id),
            representativeHeadID: nearHead.id,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let snapshot = AnalysisReviewSnapshotBuilder.make(
            input: AnalysisReviewSnapshotInput(
                results: heads.map { head in
                    LiveAssetClassificationResult(
                        assetIdentifier: head.assetIdentifier,
                        heads: [head],
                        classifications: []
                    )
                },
                currentAssetIdentifier: nil,
                currentHeads: [],
                currentClassifications: [],
                headsByID: Dictionary(
                    uniqueKeysWithValues: heads.map { ($0.id, $0) }
                ),
                characterLabelsByID: [:],
                unresolvedClusters: [cluster],
                characters: [],
                assetAspectRatiosByIdentifier: [:]
            )
        )

        XCTAssertEqual(
            snapshot.unresolvedGroups[0].members.map(\.id),
            [
                farHead.id,
                firstEquidistantHead.id,
                secondEquidistantHead.id,
                nearHead.id,
            ]
        )
    }

    func testTitleContrastPolicyResetsHysteresisForNewPage() {
        var policy = PhotoBrowserTitleContrastPolicy()

        XCTAssertEqual(policy.foregroundStyle(for: 0.1), .light)
        XCTAssertEqual(policy.foregroundStyle(for: 0.2), .light)

        policy.reset()

        XCTAssertEqual(policy.foregroundStyle(for: 0.2), .dark)
    }

    func testNormalizedBoxPaddingClampsToImage() {
        let box = NormalizedBox(minX: 0.02, minY: 0.02, maxX: 0.5, maxY: 0.5).padded(by: 0.1)
        XCTAssertEqual(box.minX, 0)
        XCTAssertEqual(box.minY, 0)
        XCTAssertGreaterThan(box.maxX, 0.5)
    }

    func testConstantsMatchPinnedModelContract() {
        XCTAssertEqual(AppConstants.embeddingDimensions, 768)
        XCTAssertEqual(AppConstants.detectorConfidence, 0.365)
        XCTAssertEqual(AppConstants.embeddingInputSize, 256)
        XCTAssertEqual(AppConstants.headPaddingRatio, 0.125)
        XCTAssertEqual(
            CharacterConfidenceVerifier.threshold(for: .head),
            0.12215048439741145
        )
        XCTAssertEqual(
            CharacterConfidenceVerifier.threshold(for: .cluster),
            0.15651868972502717
        )
        XCTAssertEqual(AppConstants.opticsMaxEpsilon, 0.199975, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMinimumSamples, 3)
        XCTAssertEqual(AppConstants.opticsMinimumClusterSize, 2)
        XCTAssertEqual(AppConstants.opticsXi, 0.03)
        XCTAssertEqual(
            AppConstants.embeddingSourceSHA256,
            "9f4f4ccd548d579a8f6c119aa11d77f132c5b6796fc2333bfc7becf243036c1d"
        )
    }

    func testCharacterConfidenceScoresMatchPinnedPhase2Policy() {
        let similarities = [0.8, 0.7, 0.6, 0.5]

        XCTAssertEqual(
            CharacterConfidenceVerifier.confidenceScore(
                similarities: similarities,
                gallerySize: 4,
                gallerySupport: 1,
                querySupport: 1,
                purpose: .head
            ),
            1.0861437127590192,
            accuracy: 0.000000000001
        )
        XCTAssertEqual(
            CharacterConfidenceVerifier.confidenceScore(
                similarities: similarities,
                gallerySize: 4,
                gallerySupport: 1,
                querySupport: 3,
                purpose: .cluster
            ),
            0.5902543744572543,
            accuracy: 0.000000000001
        )
    }

    func testCharacterConfidenceScoreClampsSupportFeatures() {
        let similarities = [0.8, 0.7]
        let maximumCalibrated = CharacterConfidenceVerifier.confidenceScore(
            similarities: similarities,
            gallerySize: 4_340,
            gallerySupport: 4,
            querySupport: 8,
            purpose: .cluster
        )
        let outOfRange = CharacterConfidenceVerifier.confidenceScore(
            similarities: similarities,
            gallerySize: 50_000,
            gallerySupport: 100,
            querySupport: 100,
            purpose: .cluster
        )

        XCTAssertEqual(outOfRange, maximumCalibrated)
    }

    func testDuplicateCharacterRegistrationAssignsHeadsToExistingCharacter() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = try await makeDuplicateRegistrationContext(
            directory: directory,
            failsAddingAssets: false
        )
        context.store.errorMessage = "이전 오류"
        let clusterID = try XCTUnwrap(
            context.store.unresolvedClusters.first?.id
        )

        let result = await context.store.registerUnresolvedCluster(
            clusterID,
            headIDs: [context.headID],
            label: "  EXISTING  "
        )

        XCTAssertTrue(result.succeeded)
        XCTAssertNil(context.store.errorMessage)
        XCTAssertEqual(
            context.store.headsByID[context.headID]?.characterID,
            context.characterID
        )
        XCTAssertFalse(
            context.store.unresolvedHeads.contains { $0.id == context.headID }
        )
    }

    func testDuplicateCharacterRegistrationKeepsHeadUnresolvedWhenAlbumAddFails() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = try await makeDuplicateRegistrationContext(
            directory: directory,
            failsAddingAssets: true
        )
        let clusterID = try XCTUnwrap(
            context.store.unresolvedClusters.first?.id
        )

        let result = await context.store.registerUnresolvedCluster(
            clusterID,
            headIDs: [context.headID],
            label: "Existing"
        )

        let snapshot = try await context.repository.snapshot()
        XCTAssertFalse(result.succeeded)
        XCTAssertNil(
            snapshot.heads.first(where: { $0.id == context.headID })?
                .characterID
        )
        XCTAssertNil(context.store.headsByID[context.headID]?.characterID)
        XCTAssertTrue(
            context.store.unresolvedHeads.contains { $0.id == context.headID }
        )
        XCTAssertTrue(
            context.store.unresolvedClusters.contains {
                $0.headIDs.contains(context.headID)
            }
        )
        XCTAssertNotNil(context.store.errorMessage)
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
            querySupport: 2,
            among: characters
        )

        XCTAssertEqual(match?.characterID, 2)
        XCTAssertEqual(match?.matchPercentage, 100)
    }

    func testUnresolvedClusterRejectsCharacterOutsideThreshold() {
        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            querySupport: 1,
            among: [
                makeCharacter(id: 1, label: "Far", embeddingIndex: 1)
            ]
        )

        XCTAssertNil(match)
    }

    func testUnresolvedClusterRejectsAmbiguousTop1WithNACVerifier() {
        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            querySupport: 3,
            among: [
                CharacterRecord(
                    id: 1,
                    label: "Top 1",
                    representativeAssetIdentifier: "asset-1",
                    representativeHeadID: UUID(),
                    mergedEmbedding: embedding(
                        atDistanceFromFirstBasis: 0.25
                    ),
                    albumIdentifier: nil,
                    memberHeadIDs: []
                ),
                CharacterRecord(
                    id: 2,
                    label: "Top 2",
                    representativeAssetIdentifier: "asset-2",
                    representativeHeadID: UUID(),
                    mergedEmbedding: embedding(
                        atDistanceFromFirstBasis: 0.3
                    ),
                    albumIdentifier: nil,
                    memberHeadIDs: []
                ),
                CharacterRecord(
                    id: 3,
                    label: "Top 3",
                    representativeAssetIdentifier: "asset-3",
                    representativeHeadID: UUID(),
                    mergedEmbedding: embedding(
                        atDistanceFromFirstBasis: 0.35
                    ),
                    albumIdentifier: nil,
                    memberHeadIDs: []
                ),
                CharacterRecord(
                    id: 4,
                    label: "Top 4",
                    representativeAssetIdentifier: "asset-4",
                    representativeHeadID: UUID(),
                    mergedEmbedding: embedding(
                        atDistanceFromFirstBasis: 0.4
                    ),
                    albumIdentifier: nil,
                    memberHeadIDs: []
                ),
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

    func testUnresolvedClusterFollowsMaximumOverlapAfterIDChange() {
        let sharedHeadID = UUID()
        let remainingHeadID = UUID()
        let otherHeadID = UUID()
        let original = ClusterResult(
            id: 0,
            label: "",
            headIDs: [sharedHeadID, remainingHeadID],
            representativeHeadID: sharedHeadID,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let regenerated = ClusterResult(
            id: 4,
            label: "",
            headIDs: [sharedHeadID, remainingHeadID],
            representativeHeadID: remainingHeadID,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let unrelated = ClusterResult(
            id: 7,
            label: "",
            headIDs: [otherHeadID],
            representativeHeadID: otherHeadID,
            mergedEmbedding: basisEmbedding(at: 1)
        )

        let match = UnresolvedClustering.cluster(
            mostOverlapping: Set(original.headIDs),
            in: [unrelated, regenerated]
        )

        XCTAssertEqual(match?.id, 4)
        XCTAssertEqual(match?.headIDs, regenerated.headIDs)
    }

    func testUnresolvedClusterKeepsNilMatchWhenClusterListIsTemporarilyEmpty() {
        let headID = UUID()
        let match = UnresolvedClustering.cluster(
            mostOverlapping: [headID],
            in: []
        )

        XCTAssertNil(match)
    }

    func testUnresolvedClusterFollowsRemainingHeadsAfterPartialAssignment() {
        let keptHeadID = UUID()
        let movedHeadID = UUID()
        let remaining = ClusterResult(
            id: 9,
            label: "",
            headIDs: [keptHeadID],
            representativeHeadID: keptHeadID,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let other = ClusterResult(
            id: 3,
            label: "",
            headIDs: [UUID()],
            representativeHeadID: UUID(),
            mergedEmbedding: basisEmbedding(at: 1)
        )

        let match = UnresolvedClustering.cluster(
            mostOverlapping: [keptHeadID, movedHeadID],
            in: [other, remaining]
        )

        XCTAssertEqual(match?.id, 9)
        XCTAssertEqual(match?.headIDs, [keptHeadID])
    }

    func testUnresolvedClusterKeepsRemainingStableIDsAfterPartialRemoval() {
        let keptFirstID = UUID()
        let keptSecondID = UUID()
        let removedID = UUID()
        let regenerated = ClusterResult(
            id: 12,
            label: "",
            headIDs: [keptSecondID, keptFirstID],
            representativeHeadID: keptFirstID,
            mergedEmbedding: basisEmbedding(at: 0)
        )
        let other = ClusterResult(
            id: 3,
            label: "",
            headIDs: [UUID()],
            representativeHeadID: UUID(),
            mergedEmbedding: basisEmbedding(at: 1)
        )

        let match = UnresolvedClustering.cluster(
            mostOverlapping: [keptFirstID, keptSecondID, removedID],
            in: [other, regenerated]
        )

        XCTAssertEqual(match?.id, 12)
        XCTAssertEqual(match?.headIDs, [keptSecondID, keptFirstID])
        XCTAssertEqual(Set(match?.headIDs ?? []), [keptFirstID, keptSecondID])
    }

    func testUnresolvedMembersKeepRemainingStableIDsAfterPartialRemoval() {
        let center = basisEmbedding(at: 0)
        let near = makeHead(
            assetIdentifier: "near",
            embedding: basisEmbedding(at: 0)
        )
        let removed = makeHead(
            assetIdentifier: "removed",
            embedding: basisEmbedding(at: 1)
        )
        let far = makeHead(
            assetIdentifier: "far",
            embedding: basisEmbedding(at: 2)
        )

        let original = UnresolvedClustering.membersFarthestFromCenter(
            [near, removed, far],
            centerEmbedding: center
        )
        let remaining = UnresolvedClustering.membersFarthestFromCenter(
            original.filter { $0.id != removed.id },
            centerEmbedding: center
        )

        XCTAssertEqual(
            Set(original.map(\.id)),
            [near.id, removed.id, far.id]
        )
        XCTAssertEqual(
            remaining.map(\.id),
            original.map(\.id).filter { $0 != removed.id }
        )
    }

    func testAssignUnresolvedClusterReturnsExactChangedHeadIDs() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = try await makeDuplicateRegistrationContext(
            directory: directory,
            failsAddingAssets: false
        )
        let clusterID = try XCTUnwrap(
            context.store.unresolvedClusters.first?.id
        )

        let result = await context.store.assignUnresolvedCluster(
            clusterID,
            headIDs: [context.headID],
            to: context.characterID
        )

        XCTAssertEqual(result, .changed([context.headID]))
    }

    func testCharacterListRankingsSortAlphabetically() {
        let characters = [
            makeCharacter(id: 1, label: "Charlie", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
            makeCharacter(id: 3, label: "Bravo", embeddingIndex: 2),
        ]

        let rankings = CharacterListSorter.rankings(
            characters,
            by: .alphabetical,
            referenceEmbedding: []
        )

        XCTAssertEqual(rankings.map(\.id), [2, 3, 1])
        XCTAssertTrue(rankings.allSatisfy { $0.matchPercentage == nil })
    }

    func testCharacterListRankingsSortBySimilarityAndExposePercentages() {
        var invalid = makeCharacter(
            id: 4,
            label: "Invalid",
            embeddingIndex: 3
        )
        invalid.mergedEmbedding = []
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 3, label: "Alpha", embeddingIndex: 0),
            invalid,
        ]

        let rankings = CharacterListSorter.rankings(
            characters,
            by: .similarity,
            referenceEmbedding: basisEmbedding(at: 0)
        )

        XCTAssertEqual(rankings.map(\.id), [3, 2, 1, 4])
        XCTAssertEqual(
            rankings.map(\.matchPercentage),
            [100, 100, 50, nil]
        )
    }

    func testCharacterListRankingsFallBackToAlphabeticalWithoutReferenceEmbedding() {
        let characters = [
            makeCharacter(id: 1, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
        ]

        let rankings = CharacterListSorter.rankings(
            characters,
            by: .similarity,
            referenceEmbedding: []
        )

        XCTAssertEqual(rankings.map(\.id), [2, 1])
        XCTAssertTrue(rankings.allSatisfy { $0.matchPercentage == nil })
    }

    func testCharacterDataArchiveContainsOnlyNamesAndMergedEmbeddings() throws {
        let character = CharacterRecord(
            id: 42,
            label: "테스트 캐릭터",
            representativeAssetIdentifier: "asset-to-exclude",
            representativeHeadID: UUID(),
            mergedEmbedding: basisEmbedding(at: 0),
            albumIdentifier: "album-to-exclude",
            memberHeadIDs: [UUID(), UUID()]
        )
        let archive = CharacterDataArchive(characters: [character])

        let data = try JSONEncoder().encode(archive)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let characters = try XCTUnwrap(
            json["characters"] as? [[String: Any]]
        )
        let exportedCharacter = try XCTUnwrap(characters.first)

        XCTAssertEqual(
            Set(json.keys),
            [
                "typeIdentifier",
                "formatVersion",
                "embeddingModelVersion",
                "characters",
            ]
        )
        XCTAssertEqual(
            Set(exportedCharacter.keys),
            ["name", "mergedEmbedding"]
        )
        XCTAssertEqual(exportedCharacter["name"] as? String, character.label)
        XCTAssertEqual(
            (exportedCharacter["mergedEmbedding"] as? [NSNumber])?.count,
            AppConstants.embeddingDimensions
        )
        XCTAssertFalse(data.contains(Data("asset-to-exclude".utf8)))
        XCTAssertFalse(data.contains(Data("album-to-exclude".utf8)))
    }

    func testCharacterDataArchiveRejectsIncorrectTypeIdentifier() {
        let archive = CharacterDataArchive(
            typeIdentifier: "com.example.unrelated-data",
            formatVersion: CharacterDataArchive.currentFormatVersion,
            embeddingModelVersion: AppConstants.embeddingModelVersion,
            characters: []
        )

        XCTAssertThrowsError(try archive.characterRecords()) { error in
            guard case CharacterDataArchiveError.invalidTypeIdentifier = error
            else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testCharacterDataArchiveRejectsIncompatibleEmbeddingModel() {
        let archive = CharacterDataArchive(
            formatVersion: CharacterDataArchive.currentFormatVersion,
            embeddingModelVersion: "different-model",
            characters: []
        )

        XCTAssertThrowsError(try archive.characterRecords()) { error in
            XCTAssertTrue(
                error is CharacterDataArchiveError,
                "Unexpected error: \(error)"
            )
        }
    }

    private func makeDuplicateRegistrationContext(
        directory: URL,
        failsAddingAssets: Bool
    ) async throws -> (
        store: AppStore,
        repository: ObjectBoxCharacterRepository,
        characterID: UInt64,
        headID: UUID
    ) {
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let head = makeHead(
            assetIdentifier: "new-asset",
            embedding: basisEmbedding(at: 0)
        )
        var character = makeCharacter(
            id: 0,
            label: "Existing",
            embeddingIndex: 0
        )
        character.representativeAssetIdentifier = head.assetIdentifier
        character.representativeHeadID = head.id
        let savedCharacters = try await repository.saveCharacters([character])
        let savedCharacter = try XCTUnwrap(savedCharacters.first)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: head.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [head]
            ),
        ])
        let store = AppStore(
            inference: CharacterRegistrationTestInferenceEngine(),
            clustering: CharacterRegistrationTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [],
                failsAddingAssets: failsAddingAssets
            )
        )
        await store.reloadPersistedData()
        await store.refreshUnresolvedClusters()
        return (store, repository, savedCharacter.id, head.id)
    }

    private func makePhotoBrowserItem(
        id: UUID,
        actionIDs: Set<UUID>
    ) -> PhotoBrowserItem {
        PhotoBrowserItem(
            id: id,
            assetIdentifier: id.uuidString,
            title: "Test",
            actionIDs: actionIDs,
            annotationHeads: [],
            transitionCropRect: nil
        )
    }

    private func embedding(
        atDistanceFromFirstBasis distance: Float
    ) -> [Float] {
        let cosine = 1 - 2 * distance
        var embedding = [Float](
            repeating: 0,
            count: AppConstants.embeddingDimensions
        )
        embedding[0] = cosine
        embedding[1] = sqrt(1 - cosine * cosine)
        return embedding
    }
}

private struct CharacterRegistrationTestInferenceEngine: InferenceEngine {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        throw AnalysisError.imageUnavailable
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        throw AnalysisError.imageUnavailable
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        DistanceMatrix(
            dimension: embeddings.count,
            values: [Float](
                repeating: 0,
                count: embeddings.count * embeddings.count
            )
        )
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        throw AnalysisError.imageUnavailable
    }
}

private struct CharacterRegistrationTestClusteringService: ClusteringService {
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        heads.enumerated().map { index, head in
            ClusterResult(
                id: index,
                label: "",
                headIDs: [head.id],
                representativeHeadID: head.id,
                mergedEmbedding: head.embedding
            )
        }
    }
}
