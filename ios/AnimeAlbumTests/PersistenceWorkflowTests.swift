import CoreGraphics
import UIKit
import XCTest
@testable import AnimeKit

@MainActor
final class PersistenceWorkflowTests: XCTestCase {
    func testPhotoSyncCursorKeepsIdentifiersAtSameTimestamp() throws {
        let date = Date(timeIntervalSince1970: 100)
        let cursor = PhotoSyncCursor(
            creationDate: date,
            processedIdentifiersAtDate: ["first"]
        )
        let next = try XCTUnwrap(cursor.advanced(through: [
            PhotoAssetRecord(
                id: "second",
                creationDate: date,
                modificationDate: nil,
                state: .pending
            )
        ]))

        XCTAssertEqual(next.creationDate, date)
        XCTAssertEqual(next.processedIdentifiersAtDate, ["first", "second"])
    }

    func testPhotoSyncCursorDropsOldBoundaryAfterAdvancing() throws {
        let cursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 100),
            processedIdentifiersAtDate: ["old"]
        )
        let nextDate = Date(timeIntervalSince1970: 101)
        let next = try XCTUnwrap(cursor.advanced(through: [
            PhotoAssetRecord(
                id: "new",
                creationDate: nextDate,
                modificationDate: nil,
                state: .pending
            )
        ]))

        XCTAssertEqual(next.creationDate, nextDate)
        XCTAssertEqual(next.processedIdentifiersAtDate, ["new"])
    }

    func testRepositoryPersistsCursorAndAnalysisBatch() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let cursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 123),
            processedIdentifiersAtDate: ["boundary"]
        )
        try await repository.saveSyncCursor(cursor)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    modificationDate: Date(timeIntervalSince1970: 456),
                    state: .processed
                ),
                heads: []
            )
        ])

        let storedCursor = try await repository.syncCursor()
        let snapshot = try await repository.snapshot()

        XCTAssertEqual(storedCursor, cursor)
        XCTAssertEqual(snapshot.photos.map(\.id), ["asset"])
        XCTAssertEqual(snapshot.photos.first?.state, .processed)
    }

    func testRepositoryPersistsDuplicateGroupsInSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "first",
                    pixelWidth: 2_000,
                    pixelHeight: 1_000,
                    format: "HEIC",
                    creationDate: Date(timeIntervalSince1970: 100)
                ),
                PhotoAssetDetails(
                    assetIdentifier: "second",
                    pixelWidth: 1_000,
                    pixelHeight: 500,
                    format: "JPEG",
                    creationDate: nil
                ),
            ],
            minimumSimilarity: 0.99
        )

        try await repository.replaceDuplicateImageGroups([group])

        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.duplicateImageGroups, [group])

        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: ["first", "second"]
            )
        )
        await store.reloadPersistedData()
        XCTAssertEqual(store.duplicateImageGroups, [group])
    }

    func testRepositoryPersistsUnresolvedClustersAcrossReopen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let head = makeHead(
            assetIdentifier: "unresolved",
            embedding: basisEmbedding(at: 0)
        )
        let cluster = ClusterResult(
            id: 7,
            label: "",
            headIDs: [head.id],
            representativeHeadID: head.id,
            mergedEmbedding: head.embedding
        )

        var repository: ObjectBoxCharacterRepository? =
            try ObjectBoxCharacterRepository(directory: directory)
        try await repository?.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: head.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [head]
            ),
        ])
        try await repository?.replaceUnresolvedClusters([cluster])
        repository = nil

        let reopened = try ObjectBoxCharacterRepository(directory: directory)
        let snapshot = try await reopened.snapshot()

        XCTAssertEqual(snapshot.unresolvedClusters, [cluster])
    }

    func testAnalysisChangeInvalidatesUnresolvedClusterCache() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let head = makeHead(
            assetIdentifier: "unresolved",
            embedding: basisEmbedding(at: 0)
        )
        let photo = PhotoAssetRecord(
            id: head.assetIdentifier,
            modificationDate: nil,
            state: .processed
        )
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(photo: photo, heads: [head]),
        ])
        try await repository.replaceUnresolvedClusters([
            ClusterResult(
                id: 0,
                label: "",
                headIDs: [head.id],
                representativeHeadID: head.id,
                mergedEmbedding: head.embedding
            ),
        ])

        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(photo: photo, heads: []),
        ])

        let snapshot = try await repository.snapshot()
        XCTAssertTrue(snapshot.unresolvedClusters.isEmpty)
    }

    func testAppStartRestoresCachedClustersWithoutRecalculation() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let head = makeHead(
            assetIdentifier: "unresolved",
            embedding: basisEmbedding(at: 0)
        )
        let cluster = ClusterResult(
            id: 0,
            label: "",
            headIDs: [head.id],
            representativeHeadID: head.id,
            mergedEmbedding: head.embedding
        )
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
        let clustering = DeletedAssetTestClusteringService()
        try await repository.replaceUnresolvedClusters(
            [cluster],
            persistenceVersion: clustering.persistenceVersion
        )
        try await repository.saveSyncCursor(
            PhotoSyncCursor(
                creationDate: Date(timeIntervalSince1970: 100),
                processedIdentifiersAtDate: []
            )
        )
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: clustering,
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [head.assetIdentifier]
            )
        )

        await store.start()

        XCTAssertEqual(store.unresolvedClusters, [cluster])
        XCTAssertNil(store.errorMessage)
        XCTAssertFalse(store.isPreparingInitialContent)
    }

    func testAppStartCalculatesClustersWhenCacheIsMissing()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let head = makeHead(
            assetIdentifier: "uncached",
            embedding: basisEmbedding(at: 0)
        )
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
        try await repository.saveSyncCursor(
            PhotoSyncCursor(
                creationDate: Date(timeIntervalSince1970: 100),
                processedIdentifiersAtDate: []
            )
        )
        let clustering = OPTICSClusteringService()
        let store = AppStore(
            inference: UnresolvedCacheTestInferenceEngine(),
            clustering: clustering,
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [head.assetIdentifier]
            )
        )

        await store.start()

        XCTAssertEqual(store.unresolvedClusters.count, 1)
        XCTAssertEqual(store.unresolvedClusters[0].headIDs, [head.id])
        XCTAssertEqual(store.unresolvedHeads.map(\.id), [head.id])
        XCTAssertNil(store.errorMessage)

        let snapshot = try await repository.snapshot(
            unresolvedClusteringVersion: clustering.persistenceVersion
        )
        XCTAssertEqual(snapshot.unresolvedClusters, store.unresolvedClusters)
    }

    func testRepositoryRejectsClustersFromDifferentClusteringVersion()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let head = makeHead(
            assetIdentifier: "versioned",
            embedding: basisEmbedding(at: 0)
        )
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
        let storedClustering = OPTICSClusteringService()
        let changedClustering = OPTICSClusteringService(
            maxEpsilon: AppConstants.opticsMaxEpsilon + 0.001
        )
        try await repository.replaceUnresolvedClusters([
            ClusterResult(
                id: 0,
                label: "",
                headIDs: [head.id],
                representativeHeadID: head.id,
                mergedEmbedding: head.embedding
            ),
        ], persistenceVersion: storedClustering.persistenceVersion)

        let snapshot = try await repository.snapshot(
            unresolvedClusteringVersion: changedClustering.persistenceVersion
        )

        XCTAssertTrue(snapshot.unresolvedClusters.isEmpty)
    }

    func testPreservingReloadKeepsUnresolvedClustersUntilRefreshReplacesThem()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let assignedHead = makeHead(
            assetIdentifier: "assigned",
            embedding: basisEmbedding(at: 0)
        )
        let remainingHead = makeHead(
            assetIdentifier: "remaining",
            embedding: basisEmbedding(at: 1)
        )
        var character = makeCharacter(
            id: 0,
            label: "Existing",
            embeddingIndex: 0
        )
        character.representativeAssetIdentifier = assignedHead.assetIdentifier
        character.representativeHeadID = assignedHead.id
        let savedCharacters = try await repository.saveCharacters([character])
        let savedCharacter = try XCTUnwrap(savedCharacters.first)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: assignedHead.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [assignedHead]
            ),
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: remainingHead.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [remainingHead]
            ),
        ])
        let assignedCluster = ClusterResult(
            id: 0,
            label: "",
            headIDs: [assignedHead.id],
            representativeHeadID: assignedHead.id,
            mergedEmbedding: assignedHead.embedding
        )
        let remainingCluster = ClusterResult(
            id: 1,
            label: "",
            headIDs: [remainingHead.id],
            representativeHeadID: remainingHead.id,
            mergedEmbedding: remainingHead.embedding
        )
        let clusteringGate = AnalysisPhaseTestGate()
        let clustering = GatedClusteringService(
            clusterIDBase: 100,
            gate: clusteringGate
        )
        try await repository.replaceUnresolvedClusters(
            [assignedCluster, remainingCluster],
            persistenceVersion: clustering.persistenceVersion
        )
        let store = AppStore(
            inference: UnresolvedCacheTestInferenceEngine(),
            clustering: clustering,
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [
                    assignedHead.assetIdentifier,
                    remainingHead.assetIdentifier,
                ]
            )
        )
        await store.reloadPersistedData()
        let displayedClusterIDs = store.unresolvedClusters.map(\.id)
        XCTAssertEqual(displayedClusterIDs, [0, 1])

        let assignment = Task {
            await store.assignUnresolvedCluster(
                assignedCluster.id,
                headIDs: [assignedHead.id],
                to: savedCharacter.id
            )
        }
        await clusteringGate.waitUntilReached()

        XCTAssertEqual(store.unresolvedClusters.map(\.id), displayedClusterIDs)
        XCTAssertFalse(store.unresolvedClusters.isEmpty)

        await clusteringGate.release()
        let result = await assignment.value

        XCTAssertEqual(result, .changed([assignedHead.id]))
        XCTAssertEqual(store.unresolvedClusters.map(\.id), [100])
        XCTAssertEqual(
            store.unresolvedClusters.first?.headIDs,
            [remainingHead.id]
        )
    }

    func testDeletingUnresolvedHeadsKeepsDisplayedClustersUntilRefreshReplacesThem()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let deletedHead = makeHead(
            assetIdentifier: "deleted",
            embedding: basisEmbedding(at: 0)
        )
        let remainingHead = makeHead(
            assetIdentifier: "remaining",
            embedding: basisEmbedding(at: 1)
        )
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: deletedHead.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [deletedHead]
            ),
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: remainingHead.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [remainingHead]
            ),
        ])
        let deletedCluster = ClusterResult(
            id: 0,
            label: "",
            headIDs: [deletedHead.id],
            representativeHeadID: deletedHead.id,
            mergedEmbedding: deletedHead.embedding
        )
        let remainingCluster = ClusterResult(
            id: 1,
            label: "",
            headIDs: [remainingHead.id],
            representativeHeadID: remainingHead.id,
            mergedEmbedding: remainingHead.embedding
        )
        let clusteringGate = AnalysisPhaseTestGate()
        let clustering = GatedClusteringService(
            clusterIDBase: 100,
            gate: clusteringGate
        )
        try await repository.replaceUnresolvedClusters(
            [deletedCluster, remainingCluster],
            persistenceVersion: clustering.persistenceVersion
        )
        let store = AppStore(
            inference: UnresolvedCacheTestInferenceEngine(),
            clustering: clustering,
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [
                    deletedHead.assetIdentifier,
                    remainingHead.assetIdentifier,
                ]
            )
        )
        await store.reloadPersistedData()
        let displayedClusterIDs = store.unresolvedClusters.map(\.id)
        XCTAssertEqual(displayedClusterIDs, [0, 1])

        let deletion = Task {
            await store.deleteUnresolvedHeads([deletedHead.id])
        }
        await clusteringGate.waitUntilReached()

        XCTAssertEqual(store.unresolvedClusters.map(\.id), displayedClusterIDs)
        XCTAssertFalse(store.unresolvedClusters.isEmpty)
        XCTAssertFalse(store.heads.contains { $0.id == deletedHead.id })
        XCTAssertTrue(
            store.unresolvedClusters.contains {
                $0.headIDs.contains(deletedHead.id)
            }
        )

        await clusteringGate.release()
        let succeeded = await deletion.value

        XCTAssertTrue(succeeded)
        XCTAssertEqual(store.unresolvedClusters.map(\.id), [100])
        XCTAssertEqual(
            store.unresolvedClusters.first?.headIDs,
            [remainingHead.id]
        )
        XCTAssertFalse(
            store.unresolvedClusters.contains {
                $0.headIDs.contains(deletedHead.id)
            }
        )
    }

    func testSplittingUnresolvedClusterKeepsDisplayedClustersUntilRefreshReplacesThem()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let separatedHead = makeHead(
            assetIdentifier: "separated",
            embedding: basisEmbedding(at: 0)
        )
        let remainingFirst = makeHead(
            assetIdentifier: "remaining-first",
            embedding: basisEmbedding(at: 1)
        )
        let remainingSecond = makeHead(
            assetIdentifier: "remaining-second",
            embedding: basisEmbedding(at: 2)
        )
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: separatedHead.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [separatedHead]
            ),
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: remainingFirst.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [remainingFirst]
            ),
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: remainingSecond.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [remainingSecond]
            ),
        ])
        let cluster = ClusterResult(
            id: 0,
            label: "",
            headIDs: [
                separatedHead.id,
                remainingFirst.id,
                remainingSecond.id,
            ],
            representativeHeadID: separatedHead.id,
            mergedEmbedding: separatedHead.embedding
        )
        let distanceGate = AnalysisPhaseTestGate()
        let clustering = DeletedAssetTestClusteringService()
        try await repository.replaceUnresolvedClusters(
            [cluster],
            persistenceVersion: clustering.persistenceVersion
        )
        let store = AppStore(
            inference: GatedDistanceInferenceEngine(gate: distanceGate),
            clustering: clustering,
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [
                    separatedHead.assetIdentifier,
                    remainingFirst.assetIdentifier,
                    remainingSecond.assetIdentifier,
                ]
            )
        )
        await store.reloadPersistedData()
        let displayedClusterIDs = store.unresolvedClusters.map(\.id)
        XCTAssertEqual(displayedClusterIDs, [0])

        let split = Task {
            await store.splitUnresolvedCluster(
                cluster.id,
                headIDs: [separatedHead.id]
            )
        }
        await distanceGate.waitUntilReached()

        XCTAssertEqual(store.unresolvedClusters.map(\.id), displayedClusterIDs)
        XCTAssertFalse(store.unresolvedClusters.isEmpty)
        XCTAssertEqual(
            store.unresolvedClusters.first?.headIDs,
            [
                separatedHead.id,
                remainingFirst.id,
                remainingSecond.id,
            ]
        )

        await distanceGate.release()
        let succeeded = await split.value

        XCTAssertTrue(succeeded)
        XCTAssertEqual(store.unresolvedClusters.count, 2)
        XCTAssertTrue(
            store.unresolvedClusters.contains {
                $0.headIDs == [separatedHead.id]
            }
        )
        XCTAssertTrue(
            store.unresolvedClusters.contains {
                Set($0.headIDs) == [remainingFirst.id, remainingSecond.id]
            }
        )
        XCTAssertFalse(
            store.unresolvedClusters.contains {
                Set($0.headIDs) == [
                    separatedHead.id,
                    remainingFirst.id,
                    remainingSecond.id,
                ]
            }
        )
    }

    func testDuplicateMergeTreatsPhotoDeletionCancellationAsNonError()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "keeper",
                    pixelWidth: 2_000,
                    pixelHeight: 1_000,
                    format: "HEIC",
                    creationDate: nil
                ),
                PhotoAssetDetails(
                    assetIdentifier: "duplicate",
                    pixelWidth: 1_000,
                    pixelHeight: 500,
                    format: "JPEG",
                    creationDate: nil
                ),
            ],
            minimumSimilarity: 0.99
        )
        try await repository.replaceDuplicateImageGroups([group])
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: ["keeper", "duplicate"],
                cancelsDeletion: true
            )
        )

        let didMerge = await store.mergeDuplicateImages(
            in: group,
            keeping: "keeper"
        )

        XCTAssertFalse(didMerge)
        XCTAssertNil(store.errorMessage)
        XCTAssertFalse(store.isMergingDuplicateImages)
        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.duplicateImageGroups, [group])
    }

    func testCharacterDataResetKeepsPhotoLibraryAlbums() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        var character = makeCharacter(
            id: 0,
            label: "Character",
            embeddingIndex: 0
        )
        character.albumIdentifier = "character-album"
        _ = try await repository.saveCharacters([character])
        let deletionTracker = AlbumDeletionTracker()
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [],
                albumDeletionTracker: deletionTracker
            )
        )
        await store.reloadPersistedData()

        await store.resetCharacterData()

        let snapshot = try await repository.snapshot()
        let deletedAlbumIdentifiers = await deletionTracker.identifiers
        XCTAssertTrue(snapshot.characters.isEmpty)
        XCTAssertTrue(deletedAlbumIdentifiers.isEmpty)
    }

    func testAlbumResetDeletesCharacterAlbumsAndCharacterData()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        var first = makeCharacter(
            id: 0,
            label: "First",
            embeddingIndex: 0
        )
        first.albumIdentifier = "first-album"
        var second = makeCharacter(
            id: 0,
            label: "Second",
            embeddingIndex: 1
        )
        second.albumIdentifier = "second-album"
        _ = try await repository.saveCharacters([first, second])
        let deletionTracker = AlbumDeletionTracker()
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [],
                albumDeletionTracker: deletionTracker
            )
        )
        await store.reloadPersistedData()

        await store.resetCharacterAlbums()

        let deletedAlbumIdentifiers = await deletionTracker.identifiers
        let snapshot = try await repository.snapshot()
        XCTAssertEqual(
            deletedAlbumIdentifiers,
            ["first-album", "second-album"]
        )
        XCTAssertTrue(snapshot.characters.isEmpty)
    }

    func testAlbumResetRestoresAlbumsWhenDatabaseResetFails()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let baseRepository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        var character = makeCharacter(
            id: 0,
            label: "Character",
            embeddingIndex: 0
        )
        character.albumIdentifier = "character-album"
        character = try await baseRepository.saveCharacters([character])[0]
        let head = makeHead(
            assetIdentifier: "character-asset",
            embedding: basisEmbedding(at: 0)
        )
        try await baseRepository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: head.assetIdentifier,
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [head]
            ),
        ])
        try await baseRepository.replaceCharacterAssignments([
            head.id: character.id,
        ])
        let albumTracker = AlbumDeletionTracker()
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: ResetFailingCharacterRepository(
                base: baseRepository
            ),
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [head.assetIdentifier],
                albumDeletionTracker: albumTracker
            )
        )
        await store.reloadPersistedData()

        await store.resetCharacterAlbums()

        let snapshot = try await baseRepository.snapshot()
        let deletedAlbumIdentifiers = await albumTracker.identifiers
        let createdAlbumLabels = await albumTracker.createdLabels
        let additions = await albumTracker.additions
        XCTAssertEqual(deletedAlbumIdentifiers, ["character-album"])
        XCTAssertEqual(createdAlbumLabels, ["Character"])
        XCTAssertEqual(
            additions["Character"],
            [head.assetIdentifier]
        )
        XCTAssertEqual(snapshot.characters.count, 1)
        XCTAssertEqual(snapshot.characters[0].albumIdentifier, "Character")
        XCTAssertNotNil(store.errorMessage)
    }

    func testRepositoryReusesPersistedPDQHashUntilPhotoChanges() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let originalDate = Date(timeIntervalSince1970: 100)
        let photo = PhotoAssetRecord(
            id: "asset",
            modificationDate: originalDate,
            state: .processed
        )
        let photoHash = PDQPhotoHash(
            assetIdentifier: photo.id,
            hash: PDQHash(words: [UInt64.max, 1, 2, 3]),
            quality: 49
        )
        var repository: ObjectBoxCharacterRepository? =
            try ObjectBoxCharacterRepository(directory: directory)
        try await repository?.saveDuplicateImageHashes([
            PDQPhotoHashRecord(
                photoHash: photoHash,
                sourceModificationDate: originalDate
            ),
        ])
        repository = nil

        let reopened = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let cached = try await reopened.duplicateImageHashes(for: [photo])
        XCTAssertEqual(cached, [photoHash])

        let editedPhoto = PhotoAssetRecord(
            id: photo.id,
            modificationDate: Date(timeIntervalSince1970: 101),
            state: .processed
        )
        let stale = try await reopened.duplicateImageHashes(
            for: [editedPhoto]
        )
        XCTAssertTrue(stale.isEmpty)
    }

    func testDuplicateScanReusesCacheUntilPhotoChanges() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let assetIdentifier = "head-asset"
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 16, height: 16)
        ).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 16))
            UIColor.white.setFill()
            context.fill(CGRect(x: 8, y: 0, width: 8, height: 16))
        }
        let photos = PDQHashCachingTestPhotoLibrary(
            assetIdentifiers: [assetIdentifier],
            modificationDate: Date(timeIntervalSince1970: 100),
            image: image
        )
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: photos
        )
        store.heads = [
            HeadDetection(
                id: UUID(),
                assetIdentifier: assetIdentifier,
                box: NormalizedBox(
                    minX: 0,
                    minY: 0,
                    maxX: 1,
                    maxY: 1
                ),
                confidence: 1,
                embedding: [],
                characterID: nil
            ),
        ]
        _ = try await store.duplicateImageScanGroups()
        _ = try await store.duplicateImageScanGroups()
        XCTAssertEqual(photos.pdqImageRequestCount, 1)
        XCTAssertEqual(photos.analysisImageRequestCount, 0)

        photos.setModificationDate(
            Date(timeIntervalSince1970: 101),
            for: assetIdentifier
        )
        _ = try await store.duplicateImageScanGroups()
        XCTAssertEqual(photos.pdqImageRequestCount, 2)
        XCTAssertEqual(photos.analysisImageRequestCount, 0)
    }

    func testPhotoSyncDoesNotRunPDQScan() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let assetIdentifier = "existing-asset"
        let photo = PhotoAssetRecord(
            id: assetIdentifier,
            modificationDate: Date(timeIntervalSince1970: 100),
            state: .processed
        )
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: photo,
                heads: [
                    HeadDetection(
                        id: UUID(),
                        assetIdentifier: assetIdentifier,
                        box: NormalizedBox(
                            minX: 0,
                            minY: 0,
                            maxX: 1,
                            maxY: 1
                        ),
                        confidence: 1,
                        embedding: [],
                        characterID: 1
                    ),
                ]
            ),
        ])
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 16, height: 16)
        ).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let photos = PDQHashCachingTestPhotoLibrary(
            assetIdentifiers: [assetIdentifier],
            modificationDate: Date(timeIntervalSince1970: 100),
            image: image
        )
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: photos
        )
        await store.reloadPersistedData()

        await store.syncNewAssets(allowDuringInitialPreparation: true)

        XCTAssertEqual(photos.pdqImageRequestCount, 0)
        XCTAssertFalse(store.isSyncing)

        await store.addSelectedAssets([assetIdentifier])

        XCTAssertEqual(photos.pdqImageRequestCount, 0)
        XCTAssertFalse(store.isBusy)
    }

    func testNewPhotoSchedulesIncrementalPDQScanAfterSyncCompletes()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let assetIdentifier = "new-asset"
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 16, height: 16)
        ).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 16))
            UIColor.white.setFill()
            context.fill(CGRect(x: 8, y: 0, width: 8, height: 16))
        }
        let photos = PDQHashCachingTestPhotoLibrary(
            assetIdentifiers: [assetIdentifier],
            modificationDate: Date(timeIntervalSince1970: 100),
            image: image
        )
        let store = AppStore(
            inference: PDQRefreshTestInferenceEngine(),
            clustering: PDQRefreshTestClusteringService(),
            repository: repository,
            photos: photos
        )
        store.access = .full

        await store.addSelectedAssets([assetIdentifier])
        let scheduledRefresh = store.automaticDuplicateImageRefreshTask

        XCTAssertFalse(store.isBusy)
        await scheduledRefresh?.value
        XCTAssertEqual(photos.analysisImageRequestCount, 1)
        XCTAssertEqual(photos.pdqImageRequestCount, 1)

        await store.addSelectedAssets([assetIdentifier])
        await store.automaticDuplicateImageRefreshTask?.value

        XCTAssertEqual(photos.analysisImageRequestCount, 1)
        XCTAssertEqual(photos.pdqImageRequestCount, 1)
    }

    func testRemovingDuplicateAssetInvalidatesPersistedGroup() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "first",
                    pixelWidth: 100,
                    pixelHeight: 100,
                    format: "HEIC",
                    creationDate: nil
                ),
                PhotoAssetDetails(
                    assetIdentifier: "second",
                    pixelWidth: 100,
                    pixelHeight: 100,
                    format: "HEIC",
                    creationDate: nil
                ),
            ],
            minimumSimilarity: 1
        )
        try await repository.replaceDuplicateImageGroups([group])

        _ = try await repository.removeAssets(["first"])

        let snapshot = try await repository.snapshot()
        XCTAssertTrue(snapshot.duplicateImageGroups.isEmpty)
    }

    func testRepositoryResetAlbumDatabaseClearsRecordsAndStartsNewCursor() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let headID = UUID()
        let savedCharacters = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "테스트 캐릭터",
                representativeAssetIdentifier: "asset",
                representativeHeadID: headID,
                mergedEmbedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "asset",
                        box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                        confidence: 1,
                        embedding: [Float](
                            repeating: 0,
                            count: AppConstants.embeddingDimensions
                        ),
                        characterID: savedCharacters[0].id
                    ),
                ]
            ),
        ])
        try await repository.saveSyncCursor(
            PhotoSyncCursor(
                creationDate: Date(timeIntervalSince1970: 100),
                processedIdentifiersAtDate: ["asset"]
            )
        )
        try await repository.replaceDuplicateImageGroups([
            DuplicateImageGroup(
                assets: [
                    PhotoAssetDetails(
                        assetIdentifier: "asset",
                        pixelWidth: 100,
                        pixelHeight: 100,
                        format: "HEIC",
                        creationDate: nil
                    ),
                    PhotoAssetDetails(
                        assetIdentifier: "duplicate",
                        pixelWidth: 100,
                        pixelHeight: 100,
                        format: "HEIC",
                        creationDate: nil
                    ),
                ],
                minimumSimilarity: 1
            ),
        ])
        let resetCursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 200),
            processedIdentifiersAtDate: []
        )

        try await repository.resetAlbumDatabase(at: resetCursor)

        let snapshot = try await repository.snapshot()
        let storedCursor = try await repository.syncCursor()
        XCTAssertTrue(snapshot.characters.isEmpty)
        XCTAssertTrue(snapshot.heads.isEmpty)
        XCTAssertTrue(snapshot.photos.isEmpty)
        XCTAssertTrue(snapshot.duplicateImageGroups.isEmpty)
        XCTAssertEqual(storedCursor, resetCursor)
    }

    func testReconcileDeletedAssetsRefreshesInMemoryState() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let headID = UUID()
        let savedCharacters = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "삭제 테스트",
                representativeAssetIdentifier: "deleted-asset",
                representativeHeadID: headID,
                mergedEmbedding: basisEmbedding(at: 0),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        let character = try XCTUnwrap(savedCharacters.first)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "deleted-asset",
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "deleted-asset",
                        box: NormalizedBox(
                            minX: 0,
                            minY: 0,
                            maxX: 1,
                            maxY: 1
                        ),
                        confidence: 1,
                        embedding: basisEmbedding(at: 0),
                        characterID: character.id
                    ),
                ]
            ),
        ])
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(existingIdentifiers: [])
        )
        await store.reloadPersistedData()
        XCTAssertEqual(store.photoRecords.map(\.id), ["deleted-asset"])
        XCTAssertEqual(store.heads.map(\.id), [headID])
        XCTAssertEqual(store.characters.map(\.id), [character.id])

        try await store.reconcileDeletedAssets()

        XCTAssertTrue(store.photoRecords.isEmpty)
        XCTAssertTrue(store.heads.isEmpty)
        XCTAssertTrue(store.characters.isEmpty)
        XCTAssertTrue(store.headsByID.isEmpty)
        XCTAssertTrue(store.headsByAssetIdentifier.isEmpty)
        XCTAssertTrue(store.unresolvedClusters.isEmpty)
    }

    func testSyncDoesNotTreatLostPhotoAccessAsAssetDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        try await repository.savePhoto(PhotoAssetRecord(
            id: "inaccessible-asset",
            modificationDate: nil,
            state: .processed
        ))
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [],
                access: .limited
            )
        )
        store.access = .full
        await store.reloadPersistedData()

        await store.syncNewAssets()

        XCTAssertEqual(store.access, .limited)
        XCTAssertEqual(store.photoRecords.map(\.id), ["inaccessible-asset"])
        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.photos.map(\.id), ["inaccessible-asset"])
    }

    func testInactiveSceneDefersPhotoSync() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 1, height: 1)
        ).image { _ in }
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: PDQHashCachingTestPhotoLibrary(
                assetIdentifiers: [],
                modificationDate: nil,
                image: image
            )
        )
        store.isPreparingInitialContent = false
        store.setSceneActive(false)

        await store.syncNewAssets()

        XCTAssertTrue(store.syncRequestedWhileBusy)
        XCTAssertNil(store.activeSyncTask)
        XCTAssertFalse(store.isSyncing)
    }

    func testRepositoryRestoresCharacterRelationshipsAcrossReopen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let headID = UUID()

        var repository: ObjectBoxCharacterRepository? = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let savedCharacters = try await repository?.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "Persisted",
                representativeAssetIdentifier: "asset",
                representativeHeadID: headID,
                mergedEmbedding: basisEmbedding(at: 0),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        let savedCharacter = try XCTUnwrap(savedCharacters?.first)
        try await repository?.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    creationDate: Date(timeIntervalSince1970: 100),
                    modificationDate: Date(timeIntervalSince1970: 200),
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "asset",
                        box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                        confidence: 1,
                        embedding: basisEmbedding(at: 0),
                        characterID: savedCharacter.id
                    ),
                ]
            ),
        ])
        repository = nil

        let reopened = try ObjectBoxCharacterRepository(directory: directory)
        let snapshot = try await reopened.snapshot()

        XCTAssertEqual(snapshot.characters.map(\.id), [savedCharacter.id])
        XCTAssertEqual(snapshot.characters.first?.albumIdentifier, "album")
        XCTAssertEqual(snapshot.characters.first?.memberHeadIDs, [headID])
        XCTAssertEqual(snapshot.heads.first?.characterID, savedCharacter.id)
        XCTAssertEqual(snapshot.photos.map(\.id), ["asset"])
    }

    func testCharacterDataMergeKeepsExistingCharacterAndAddsNewName() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let existingEmbedding = basisEmbedding(at: 0)
        let saved = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "Existing",
                representativeAssetIdentifier: "local-asset",
                representativeHeadID: UUID(),
                mergedEmbedding: existingEmbedding,
                albumIdentifier: "local-album",
                memberHeadIDs: []
            ),
        ])
        let existing = try XCTUnwrap(saved.first)
        let archive = CharacterDataArchive(
            formatVersion: CharacterDataArchive.currentFormatVersion,
            embeddingModelVersion: AppConstants.embeddingModelVersion,
            characters: [
                .init(
                    name: "existing",
                    mergedEmbedding: basisEmbedding(at: 1)
                ),
                .init(
                    name: "New",
                    mergedEmbedding: basisEmbedding(at: 2)
                ),
            ]
        )

        try await repository.importCharacterData(archive, mode: .merge)

        let snapshot = try await repository.snapshot()
        XCTAssertEqual(Set(snapshot.characters.map(\.label)), ["Existing", "New"])
        let kept = try XCTUnwrap(
            snapshot.characters.first { $0.label == "Existing" }
        )
        XCTAssertEqual(kept.id, existing.id)
        XCTAssertEqual(kept.mergedEmbedding, existingEmbedding)
        XCTAssertEqual(kept.albumIdentifier, "local-album")
    }

    func testCharacterDataReplaceUnassignsHeadsAndReplacesCharacters() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let headID = UUID()
        let saved = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "Existing",
                representativeAssetIdentifier: "asset",
                representativeHeadID: headID,
                mergedEmbedding: basisEmbedding(at: 0),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        let existing = try XCTUnwrap(saved.first)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "asset",
                        box: NormalizedBox(
                            minX: 0,
                            minY: 0,
                            maxX: 1,
                            maxY: 1
                        ),
                        confidence: 1,
                        embedding: basisEmbedding(at: 0),
                        characterID: existing.id
                    ),
                ]
            ),
        ])
        let archive = CharacterDataArchive(
            formatVersion: CharacterDataArchive.currentFormatVersion,
            embeddingModelVersion: AppConstants.embeddingModelVersion,
            characters: [
                .init(
                    name: "Imported",
                    mergedEmbedding: basisEmbedding(at: 1)
                ),
            ]
        )

        try await repository.importCharacterData(archive, mode: .replace)

        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.characters.map(\.label), ["Imported"])
        XCTAssertEqual(snapshot.characters.first?.memberHeadIDs, [])
        XCTAssertNil(snapshot.heads.first?.characterID)
        XCTAssertEqual(snapshot.photos.map(\.id), ["asset"])
    }

    func testAnalysisPhaseTracksPreparationOrganizationAndCompletion()
        async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(
            directory: directory
        )
        let preparationGate = AnalysisPhaseTestGate()
        let detectionGate = AnalysisPhaseTestGate()
        let assetIdentifier = "phase-asset"
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 16, height: 16)
        ).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let store = AppStore(
            inference: AnalysisPhaseTestInferenceEngine(
                preparationGate: preparationGate,
                detectionGate: detectionGate
            ),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: PDQHashCachingTestPhotoLibrary(
                assetIdentifiers: [assetIdentifier],
                modificationDate: nil,
                image: image
            )
        )
        let analysisTask = Task { @MainActor in
            try await store.processIncrementalAssets([
                PhotoAssetRecord(
                    id: assetIdentifier,
                    modificationDate: nil,
                    state: .pending
                ),
            ])
        }

        await preparationGate.waitUntilReached()
        XCTAssertEqual(store.analysisPhase, .preparing)

        await preparationGate.release()
        await detectionGate.waitUntilReached()
        XCTAssertEqual(store.analysisPhase, .organizing)

        await detectionGate.release()
        _ = try await analysisTask.value
        XCTAssertEqual(store.analysisPhase, .completed)
    }

    func testDeferredInferenceEngineCreatesServiceOnceForConcurrentCalls()
        async throws {
        let factoryCounter = DeferredServiceFactoryCounter()
        let engine = DeferredInferenceEngine {
            factoryCounter.increment()
            return DeferredServiceTestInferenceEngine()
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<16 {
                group.addTask {
                    try await engine.prepareModels()
                }
            }
            try await group.waitForAll()
        }

        XCTAssertEqual(factoryCounter.value, 1)
    }

    func testDeferredInferenceEngineRetriesFactoryAfterFailure() async throws {
        let factoryCounter = DeferredServiceFactoryCounter()
        let engine = DeferredInferenceEngine {
            factoryCounter.increment()
            if factoryCounter.value == 1 {
                throw DeferredServiceTestError.initializationFailed
            }
            return DeferredServiceTestInferenceEngine()
        }

        do {
            try await engine.prepareModels()
            XCTFail("초기화 실패가 호출자에게 전달되어야 합니다.")
        } catch DeferredServiceTestError.initializationFailed {
        } catch {
            XCTFail("예상하지 못한 오류: \(error)")
        }

        try await engine.prepareModels()

        XCTAssertEqual(factoryCounter.value, 2)
    }
}

private enum DeferredServiceTestError: Error {
    case initializationFailed
}

private final class DeferredServiceFactoryCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.withLock { count }
    }

    func increment() {
        lock.withLock { count += 1 }
    }
}

private actor DeferredServiceTestInferenceEngine: InferenceEngine {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        []
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        []
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        DistanceMatrix(dimension: 0, values: [])
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        []
    }
}

private actor AnalysisPhaseTestGate {
    private var isReached = false
    private var reachedContinuations: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    func reachAndWait() async {
        isReached = true
        let continuations = reachedContinuations
        reachedContinuations.removeAll()
        continuations.forEach { $0.resume() }
        await withCheckedContinuation { continuation in
            releaseContinuation = continuation
        }
    }

    func waitUntilReached() async {
        guard !isReached else { return }
        await withCheckedContinuation { continuation in
            reachedContinuations.append(continuation)
        }
    }

    func release() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

private actor AnalysisPhaseTestInferenceEngine: InferenceEngine {
    let preparationGate: AnalysisPhaseTestGate
    let detectionGate: AnalysisPhaseTestGate

    init(
        preparationGate: AnalysisPhaseTestGate,
        detectionGate: AnalysisPhaseTestGate
    ) {
        self.preparationGate = preparationGate
        self.detectionGate = detectionGate
    }

    func prepareModels() async throws {
        await preparationGate.reachAndWait()
    }

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        await detectionGate.reachAndWait()
        return []
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        []
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        DistanceMatrix(dimension: 0, values: [])
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        []
    }
}

struct DeletedAssetTestInferenceEngine: InferenceEngine {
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
        throw AnalysisError.imageUnavailable
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        throw AnalysisError.imageUnavailable
    }
}

private struct UnresolvedCacheTestInferenceEngine: InferenceEngine {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        []
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        detection.embedding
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
        [Float](repeating: 0, count: candidates.count)
    }
}

private struct GatedDistanceInferenceEngine: InferenceEngine {
    let gate: AnalysisPhaseTestGate

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        []
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        detection.embedding
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        await gate.reachAndWait()
        return DistanceMatrix(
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
        [Float](repeating: 0, count: candidates.count)
    }
}

struct DeletedAssetTestClusteringService: ClusteringService {
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        throw AnalysisError.imageUnavailable
    }
}

private struct GatedClusteringService: ClusteringService {
    let clusterIDBase: Int
    let gate: AnalysisPhaseTestGate

    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        await gate.reachAndWait()
        return heads.enumerated().map { index, head in
            ClusterResult(
                id: clusterIDBase + index,
                label: "",
                headIDs: [head.id],
                representativeHeadID: head.id,
                mergedEmbedding: head.embedding
            )
        }
    }
}

private struct PDQRefreshTestInferenceEngine: InferenceEngine {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        [
            HeadDetection(
                id: UUID(),
                assetIdentifier: "assigned-by-pipeline",
                box: NormalizedBox(
                    minX: 0,
                    minY: 0,
                    maxX: 1,
                    maxY: 1
                ),
                confidence: 1,
                embedding: []
            ),
        ]
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        basisEmbedding(at: 0)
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
        []
    }
}

private struct PDQRefreshTestClusteringService: ClusteringService {
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        []
    }
}

private struct ResetFailingCharacterRepository: CharacterRepository {
    let base: ObjectBoxCharacterRepository

    func snapshot(
        unresolvedClusteringVersion: String
    ) async throws -> PersistenceSnapshot {
        try await base.snapshot(
            unresolvedClusteringVersion: unresolvedClusteringVersion
        )
    }

    func savePhoto(_ photo: PhotoAssetRecord) async throws {
        try await base.savePhoto(photo)
    }

    func replaceAnalyses(_ updates: [PhotoAnalysisUpdate]) async throws {
        try await base.replaceAnalyses(updates)
    }

    func replaceDuplicateImageGroups(
        _ groups: [DuplicateImageGroup]
    ) async throws {
        try await base.replaceDuplicateImageGroups(groups)
    }

    func replaceUnresolvedClusters(
        _ clusters: [ClusterResult],
        persistenceVersion: String
    ) async throws {
        try await base.replaceUnresolvedClusters(
            clusters,
            persistenceVersion: persistenceVersion
        )
    }

    func duplicateImageHashes(
        for photos: [PhotoAssetRecord]
    ) async throws -> [PDQPhotoHash] {
        try await base.duplicateImageHashes(for: photos)
    }

    func saveDuplicateImageHashes(
        _ records: [PDQPhotoHashRecord]
    ) async throws {
        try await base.saveDuplicateImageHashes(records)
    }

    func saveCharacters(
        _ characters: [CharacterRecord]
    ) async throws -> [CharacterRecord] {
        try await base.saveCharacters(characters)
    }

    func importCharacterData(
        _ archive: CharacterDataArchive,
        mode: CharacterDataImportMode
    ) async throws {
        try await base.importCharacterData(archive, mode: mode)
    }

    func character(id: UInt64) async throws -> CharacterRecord? {
        try await base.character(id: id)
    }

    func heads(characterID: UInt64) async throws -> [HeadDetection] {
        try await base.heads(characterID: characterID)
    }

    func assetsNeedingProcessing(
        _ photos: [PhotoAssetRecord]
    ) async throws -> [PhotoAssetRecord] {
        try await base.assetsNeedingProcessing(photos)
    }

    func removeAssets(
        _ identifiers: Set<String>
    ) async throws -> Set<UInt64> {
        try await base.removeAssets(identifiers)
    }

    func deleteUnassignedHeads(_ identifiers: Set<UUID>) async throws {
        try await base.deleteUnassignedHeads(identifiers)
    }

    func resetUnassignedAnalysis() async throws -> Int {
        try await base.resetUnassignedAnalysis()
    }

    func deleteCharacter(_ id: UInt64) async throws {
        try await base.deleteCharacter(id)
    }

    func nearestCharacters(
        to embedding: [Float],
        count: Int
    ) async throws -> [(CharacterRecord, Float)] {
        try await base.nearestCharacters(to: embedding, count: count)
    }

    func replaceCharacterAssignments(
        _ assignments: [UUID: UInt64?]
    ) async throws {
        try await base.replaceCharacterAssignments(assignments)
    }

    func replaceUnresolvedGroupAssignments(
        _ assignments: [UUID: UUID?]
    ) async throws {
        try await base.replaceUnresolvedGroupAssignments(assignments)
    }

    func syncCursor() async throws -> PhotoSyncCursor? {
        try await base.syncCursor()
    }

    func saveSyncCursor(_ cursor: PhotoSyncCursor) async throws {
        try await base.saveSyncCursor(cursor)
    }

    func resetAlbumDatabase(at cursor: PhotoSyncCursor) async throws {
        throw AnalysisError.imageUnavailable
    }
}

struct DeletedAssetTestPhotoLibrary: PhotoLibraryService {
    let existingIdentifiers: Set<String>
    var access: PhotoLibraryAccess = .full
    var failsAddingAssets = false
    var cancelsDeletion = false
    var albumDeletionTracker: AlbumDeletionTracker? = nil

    func authorizationStatus() async -> PhotoLibraryAccess { access }
    func requestFullAccess() async -> PhotoLibraryAccess { access }

    func assetsCreated(
        after cursor: PhotoSyncCursor
    ) async throws -> [PhotoAssetRecord] { [] }

    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord] { [] }

    func assetDetails(
        identifiers: [String]
    ) async throws -> [PhotoAssetDetails] { [] }

    func image(for assetIdentifier: String) async throws -> UIImage {
        throw AnalysisError.imageUnavailable
    }

    func thumbnail(
        for assetIdentifier: String,
        size: CGSize
    ) async -> UIImage? { nil }

    func createOrFetchAlbum(
        label: String,
        knownIdentifier: String?
    ) async throws -> String {
        if let knownIdentifier { return knownIdentifier }
        await albumDeletionTracker?.recordCreation(label)
        return label
    }

    func renameAlbum(
        _ identifier: String,
        to label: String
    ) async throws {}

    func deleteAlbum(_ identifier: String) async throws {
        await albumDeletionTracker?.record(identifier)
    }

    func addAssets(
        _ assetIdentifiers: Set<String>,
        toAlbum identifier: String
    ) async throws {
        await albumDeletionTracker?.recordAddition(
            assetIdentifiers,
            toAlbum: identifier
        )
        if failsAddingAssets {
            throw AnalysisError.imageUnavailable
        }
    }

    func removeAssets(
        _ assetIdentifiers: Set<String>,
        fromAlbum identifier: String
    ) async throws {}

    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {
        if cancelsDeletion {
            throw CancellationError()
        }
    }

    func existingAssetIdentifiers(
        _ identifiers: Set<String>
    ) async throws -> Set<String> {
        identifiers.intersection(existingIdentifiers)
    }

    func startObservingChanges(
        _ handler: @escaping @Sendable () -> Void
    ) async {}

    func stopObservingChanges() async {}
}

actor AlbumDeletionTracker {
    private(set) var identifiers: Set<String> = []
    private(set) var createdLabels: Set<String> = []
    private(set) var additions: [String: Set<String>] = [:]

    func record(_ identifier: String) {
        identifiers.insert(identifier)
    }

    func recordCreation(_ label: String) {
        createdLabels.insert(label)
    }

    func recordAddition(
        _ assetIdentifiers: Set<String>,
        toAlbum identifier: String
    ) {
        additions[identifier, default: []].formUnion(assetIdentifiers)
    }
}

final class PDQHashCachingTestPhotoLibrary: PhotoLibraryService,
    @unchecked Sendable {
    private let assetIdentifiers: Set<String>
    private let image: UIImage
    private let stateLock = NSLock()
    private var modificationDatesByIdentifier: [String: Date]
    private var analysisImageRequests = 0
    private var pdqImageRequests = 0

    init(
        assetIdentifiers: Set<String>,
        modificationDate: Date?,
        image: UIImage
    ) {
        self.assetIdentifiers = assetIdentifiers
        modificationDatesByIdentifier = Dictionary(
            uniqueKeysWithValues: assetIdentifiers.compactMap { identifier in
                modificationDate.map { (identifier, $0) }
            }
        )
        self.image = image
    }

    var analysisImageRequestCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return analysisImageRequests
    }

    var pdqImageRequestCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return pdqImageRequests
    }

    func setModificationDate(
        _ date: Date,
        for assetIdentifier: String
    ) {
        stateLock.lock()
        modificationDatesByIdentifier[assetIdentifier] = date
        stateLock.unlock()
    }

    func authorizationStatus() async -> PhotoLibraryAccess { .full }
    func requestFullAccess() async -> PhotoLibraryAccess { .full }

    func assetsCreated(
        after cursor: PhotoSyncCursor
    ) async throws -> [PhotoAssetRecord] { [] }

    func assets(
        identifiers: [String]
    ) async throws -> [PhotoAssetRecord] {
        let modificationDates = modificationDatesSnapshot()
        return identifiers.compactMap { identifier in
            guard assetIdentifiers.contains(identifier) else { return nil }
            return PhotoAssetRecord(
                id: identifier,
                modificationDate: modificationDates[identifier],
                state: .processed
            )
        }
    }

    func assetDetails(
        identifiers: [String]
    ) async throws -> [PhotoAssetDetails] {
        identifiers.compactMap { identifier in
            guard assetIdentifiers.contains(identifier) else { return nil }
            return PhotoAssetDetails(
                assetIdentifier: identifier,
                pixelWidth: 16,
                pixelHeight: 16,
                format: "PNG",
                creationDate: nil
            )
        }
    }

    func image(for assetIdentifier: String) async throws -> UIImage {
        guard assetIdentifiers.contains(assetIdentifier) else {
            throw AnalysisError.imageUnavailable
        }
        return stateLock.withLock {
            analysisImageRequests += 1
            return image
        }
    }

    func pdqImage(for assetIdentifier: String) async throws -> UIImage {
        guard assetIdentifiers.contains(assetIdentifier) else {
            throw AnalysisError.imageUnavailable
        }
        return stateLock.withLock {
            pdqImageRequests += 1
            return image
        }
    }

    private func modificationDatesSnapshot() -> [String: Date] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return modificationDatesByIdentifier
    }

    func thumbnail(
        for assetIdentifier: String,
        size: CGSize
    ) async -> UIImage? { nil }

    func createOrFetchAlbum(
        label: String,
        knownIdentifier: String?
    ) async throws -> String { knownIdentifier ?? label }

    func renameAlbum(
        _ identifier: String,
        to label: String
    ) async throws {}

    func deleteAlbum(_ identifier: String) async throws {}

    func addAssets(
        _ assetIdentifiers: Set<String>,
        toAlbum identifier: String
    ) async throws {}

    func removeAssets(
        _ assetIdentifiers: Set<String>,
        fromAlbum identifier: String
    ) async throws {}

    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {}

    func existingAssetIdentifiers(
        _ identifiers: Set<String>
    ) async throws -> Set<String> {
        identifiers.intersection(assetIdentifiers)
    }

    func startObservingChanges(
        _ handler: @escaping @Sendable () -> Void
    ) async {}

    func stopObservingChanges() async {}
}
