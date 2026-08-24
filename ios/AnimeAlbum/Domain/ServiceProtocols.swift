import UIKit

struct PhotoThumbnailCacheRequest: Hashable, Sendable {
    let assetIdentifier: String
    let pixelWidth: Int
    let pixelHeight: Int

    var size: CGSize {
        CGSize(width: pixelWidth, height: pixelHeight)
    }
}

struct PhotoThumbnailUpdate: @unchecked Sendable {
    let image: UIImage
    let isFinal: Bool
}

struct PDQImageSource: @unchecked Sendable {
    let assetIdentifier: String
    let image: UIImage
}

protocol InferenceEngine: Sendable {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection]
    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float]
    func pairwiseDistances(for embeddings: [[Float]]) async throws -> DistanceMatrix
    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float]
    func prepareModels() async throws
}

extension InferenceEngine {
    func prepareModels() async throws {}
}

protocol ClusteringService: Sendable {
    var persistenceVersion: String { get }
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult]
}

extension ClusteringService {
    var persistenceVersion: String {
        UnresolvedClustering.persistenceVersion(
            clusteringConfiguration: String(reflecting: Self.self)
        )
    }
}

protocol CharacterRepository: Sendable {
    func snapshot(
        unresolvedClusteringVersion: String
    ) async throws -> PersistenceSnapshot
    func savePhoto(_ photo: PhotoAssetRecord) async throws
    func replaceAnalyses(_ updates: [PhotoAnalysisUpdate]) async throws
    func replaceDuplicateImageGroups(
        _ groups: [DuplicateImageGroup]
    ) async throws
    func replaceUnresolvedClusters(
        _ clusters: [ClusterResult],
        persistenceVersion: String
    ) async throws
    func duplicateImageHashes(
        for photos: [PhotoAssetRecord]
    ) async throws -> [PDQPhotoHash]
    func saveDuplicateImageHashes(
        _ records: [PDQPhotoHashRecord]
    ) async throws
    func saveCharacters(_ characters: [CharacterRecord]) async throws -> [CharacterRecord]
    func importCharacterData(
        _ archive: CharacterDataArchive,
        mode: CharacterDataImportMode
    ) async throws
    func character(id: UInt64) async throws -> CharacterRecord?
    func heads(characterID: UInt64) async throws -> [HeadDetection]
    func assetsNeedingProcessing(_ photos: [PhotoAssetRecord]) async throws -> [PhotoAssetRecord]
    func removeAssets(_ identifiers: Set<String>) async throws -> Set<UInt64>
    func deleteUnassignedHeads(_ identifiers: Set<UUID>) async throws
    func resetUnassignedAnalysis() async throws -> Int
    func deleteCharacter(_ id: UInt64) async throws
    func nearestCharacters(to embedding: [Float], count: Int) async throws -> [(CharacterRecord, Float)]
    func replaceCharacterAssignments(_ assignments: [UUID: UInt64?]) async throws
    func replaceUnresolvedGroupAssignments(_ assignments: [UUID: UUID?]) async throws
    func syncCursor() async throws -> PhotoSyncCursor?
    func saveSyncCursor(_ cursor: PhotoSyncCursor) async throws
    func resetAlbumDatabase(at cursor: PhotoSyncCursor) async throws
}

protocol PhotoThumbnailProviding: Sendable {
    func startCachingThumbnails(_ requests: [PhotoThumbnailCacheRequest]) async
    func stopCachingThumbnails(_ requests: [PhotoThumbnailCacheRequest]) async
    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage?
    func thumbnailUpdates(
        for assetIdentifier: String,
        size: CGSize
    ) -> AsyncStream<PhotoThumbnailUpdate>
}

extension PhotoThumbnailProviding {
    func startCachingThumbnails(_ requests: [PhotoThumbnailCacheRequest]) async {}
    func stopCachingThumbnails(_ requests: [PhotoThumbnailCacheRequest]) async {}

    func thumbnailUpdates(
        for assetIdentifier: String,
        size: CGSize
    ) -> AsyncStream<PhotoThumbnailUpdate> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                if let image = await thumbnail(
                    for: assetIdentifier,
                    size: size
                ) {
                    continuation.yield(
                        PhotoThumbnailUpdate(image: image, isFinal: true)
                    )
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

protocol PhotoLibraryService: PhotoThumbnailProviding {
    func authorizationStatus() async -> PhotoLibraryAccess
    func requestFullAccess() async -> PhotoLibraryAccess
    func assetsCreated(after cursor: PhotoSyncCursor) async throws -> [PhotoAssetRecord]
    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord]
    func assetDetails(identifiers: [String]) async throws -> [PhotoAssetDetails]
    func image(for assetIdentifier: String) async throws -> UIImage
    func pdqImage(for assetIdentifier: String) async throws -> UIImage
    func pdqImages(for assetIdentifiers: [String]) async throws
        -> [PDQImageSource]
    func startCachingImages(for assetIdentifiers: [String]) async
    func stopCachingImages(for assetIdentifiers: [String]) async
    func startCachingPDQImages(for assetIdentifiers: [String]) async
    func stopCachingPDQImages(for assetIdentifiers: [String]) async
    func createOrFetchAlbum(label: String, knownIdentifier: String?) async throws -> String
    func renameAlbum(_ identifier: String, to label: String) async throws
    func deleteAlbum(_ identifier: String) async throws
    func deleteAlbums(_ identifiers: Set<String>) async throws
    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws
    func removeAssets(_ assetIdentifiers: Set<String>, fromAlbum identifier: String) async throws
    func deleteAssets(_ assetIdentifiers: Set<String>) async throws
    func existingAssetIdentifiers(_ identifiers: Set<String>) async throws -> Set<String>
    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) async
    func stopObservingChanges() async
}

extension PhotoLibraryService {
    func deleteAlbums(_ identifiers: Set<String>) async throws {
        for identifier in identifiers {
            try await deleteAlbum(identifier)
        }
    }

    func pdqImage(for assetIdentifier: String) async throws -> UIImage {
        try await image(for: assetIdentifier)
    }

    func pdqImages(for assetIdentifiers: [String]) async throws
        -> [PDQImageSource] {
        try await withThrowingTaskGroup(of: PDQImageSource.self) { group in
            for assetIdentifier in assetIdentifiers {
                group.addTask(priority: .userInitiated) {
                    PDQImageSource(
                        assetIdentifier: assetIdentifier,
                        image: try await pdqImage(for: assetIdentifier)
                    )
                }
            }
            var images: [PDQImageSource] = []
            images.reserveCapacity(assetIdentifiers.count)
            for try await image in group {
                images.append(image)
            }
            return images
        }
    }

    func startCachingImages(for assetIdentifiers: [String]) async {}
    func stopCachingImages(for assetIdentifiers: [String]) async {}

    func startCachingPDQImages(for assetIdentifiers: [String]) async {
        await startCachingImages(for: assetIdentifiers)
    }

    func stopCachingPDQImages(for assetIdentifiers: [String]) async {
        await stopCachingImages(for: assetIdentifiers)
    }
}
