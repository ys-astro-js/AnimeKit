import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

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

    func testRepositoryReopensExistingSchemaWithoutLosingSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let headID = UUID()
        let cursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 400),
            processedIdentifiersAtDate: ["asset"]
        )
        let duplicateGroup = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "asset",
                    pixelWidth: 2_000,
                    pixelHeight: 1_000,
                    format: "HEIC",
                    creationDate: Date(timeIntervalSince1970: 100)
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
        try await repository?.saveSyncCursor(cursor)
        try await repository?.replaceDuplicateImageGroups([duplicateGroup])
        repository = nil

        let reopened = try ObjectBoxCharacterRepository(directory: directory)
        let snapshot = try await reopened.snapshot()
        let reopenedCursor = try await reopened.syncCursor()

        XCTAssertEqual(snapshot.characters.map(\.id), [savedCharacter.id])
        XCTAssertEqual(snapshot.characters.first?.albumIdentifier, "album")
        XCTAssertEqual(snapshot.characters.first?.memberHeadIDs, [headID])
        XCTAssertEqual(snapshot.heads.first?.characterID, savedCharacter.id)
        XCTAssertEqual(snapshot.photos.map(\.id), ["asset"])
        XCTAssertEqual(snapshot.duplicateImageGroups, [duplicateGroup])
        XCTAssertEqual(reopenedCursor, cursor)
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
            embeddingModelVersion: AppConstants.ccipModelVersion,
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
            embeddingModelVersion: AppConstants.ccipModelVersion,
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

struct DeletedAssetTestClusteringService: ClusteringService {
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        throw AnalysisError.imageUnavailable
    }
}

struct DeletedAssetTestPhotoLibrary: PhotoLibraryService {
    let existingIdentifiers: Set<String>
    var access: PhotoLibraryAccess = .full
    var failsAddingAssets = false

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
    ) async throws -> String { knownIdentifier ?? label }

    func renameAlbum(
        _ identifier: String,
        to label: String
    ) async throws {}

    func deleteAlbum(_ identifier: String) async throws {}

    func addAssets(
        _ assetIdentifiers: Set<String>,
        toAlbum identifier: String
    ) async throws {
        if failsAddingAssets {
            throw AnalysisError.imageUnavailable
        }
    }

    func removeAssets(
        _ assetIdentifiers: Set<String>,
        fromAlbum identifier: String
    ) async throws {}

    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {}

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
