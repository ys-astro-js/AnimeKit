import UIKit

private actor DeferredDependency<Service: Sendable> {
    typealias Factory = @Sendable () throws -> Service

    private struct PendingService: Sendable {
        let id: UUID
        let task: Task<Service, Error>
    }

    private let factory: Factory
    private var pendingService: PendingService?

    init(factory: @escaping Factory) {
        self.factory = factory
    }

    func resolve() async throws -> Service {
        if let pendingService {
            return try await value(from: pendingService)
        }
        let factory = self.factory
        let task = Task.detached(priority: .userInitiated) {
            try factory()
        }
        let pendingService = PendingService(id: UUID(), task: task)
        self.pendingService = pendingService
        return try await value(from: pendingService)
    }

    private func value(from pendingService: PendingService) async throws -> Service {
        do {
            return try await pendingService.task.value
        } catch {
            if self.pendingService?.id == pendingService.id {
                self.pendingService = nil
            }
            throw error
        }
    }
}

struct DeferredInferenceEngine: InferenceEngine {
    typealias Factory = @Sendable () throws -> any InferenceEngine

    private let dependency: DeferredDependency<any InferenceEngine>

    init(factory: @escaping Factory) {
        dependency = DeferredDependency(factory: factory)
    }

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        try Task.checkCancellation()
        let engine = try await dependency.resolve()
        try Task.checkCancellation()
        return try await engine.detectHeads(in: image)
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        try Task.checkCancellation()
        let engine = try await dependency.resolve()
        try Task.checkCancellation()
        return try await engine.embedding(for: image, detection: detection)
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        try Task.checkCancellation()
        let engine = try await dependency.resolve()
        try Task.checkCancellation()
        return try await engine.pairwiseDistances(for: embeddings)
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        try Task.checkCancellation()
        let engine = try await dependency.resolve()
        try Task.checkCancellation()
        return try await engine.distances(
            query: query,
            candidates: candidates
        )
    }

    func prepareModels() async throws {
        try Task.checkCancellation()
        let engine = try await dependency.resolve()
        try Task.checkCancellation()
        try await engine.prepareModels()
    }
}

struct DeferredCharacterRepository: CharacterRepository {
    typealias Factory = @Sendable () throws -> any CharacterRepository

    private let dependency: DeferredDependency<any CharacterRepository>

    init(factory: @escaping Factory) {
        dependency = DeferredDependency(factory: factory)
    }

    func snapshot(
        unresolvedClusteringVersion: String
    ) async throws -> PersistenceSnapshot {
        let repository = try await dependency.resolve()
        return try await repository.snapshot(
            unresolvedClusteringVersion: unresolvedClusteringVersion
        )
    }

    func savePhoto(_ photo: PhotoAssetRecord) async throws {
        let repository = try await dependency.resolve()
        try await repository.savePhoto(photo)
    }

    func replaceAnalyses(_ updates: [PhotoAnalysisUpdate]) async throws {
        let repository = try await dependency.resolve()
        try await repository.replaceAnalyses(updates)
    }

    func replaceDuplicateImageGroups(
        _ groups: [DuplicateImageGroup]
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.replaceDuplicateImageGroups(groups)
    }

    func replaceUnresolvedClusters(
        _ clusters: [ClusterResult],
        persistenceVersion: String
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.replaceUnresolvedClusters(
            clusters,
            persistenceVersion: persistenceVersion
        )
    }

    func duplicateImageHashes(
        for photos: [PhotoAssetRecord]
    ) async throws -> [PDQPhotoHash] {
        let repository = try await dependency.resolve()
        return try await repository.duplicateImageHashes(for: photos)
    }

    func saveDuplicateImageHashes(
        _ records: [PDQPhotoHashRecord]
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.saveDuplicateImageHashes(records)
    }

    func saveCharacters(
        _ characters: [CharacterRecord]
    ) async throws -> [CharacterRecord] {
        let repository = try await dependency.resolve()
        return try await repository.saveCharacters(characters)
    }

    func importCharacterData(
        _ archive: CharacterDataArchive,
        mode: CharacterDataImportMode
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.importCharacterData(archive, mode: mode)
    }

    func character(id: UInt64) async throws -> CharacterRecord? {
        let repository = try await dependency.resolve()
        return try await repository.character(id: id)
    }

    func heads(characterID: UInt64) async throws -> [HeadDetection] {
        let repository = try await dependency.resolve()
        return try await repository.heads(characterID: characterID)
    }

    func assetsNeedingProcessing(
        _ photos: [PhotoAssetRecord]
    ) async throws -> [PhotoAssetRecord] {
        let repository = try await dependency.resolve()
        return try await repository.assetsNeedingProcessing(photos)
    }

    func removeAssets(
        _ identifiers: Set<String>
    ) async throws -> Set<UInt64> {
        let repository = try await dependency.resolve()
        return try await repository.removeAssets(identifiers)
    }

    func deleteUnassignedHeads(_ identifiers: Set<UUID>) async throws {
        let repository = try await dependency.resolve()
        try await repository.deleteUnassignedHeads(identifiers)
    }

    func resetUnassignedAnalysis() async throws -> Int {
        let repository = try await dependency.resolve()
        return try await repository.resetUnassignedAnalysis()
    }

    func deleteCharacter(_ id: UInt64) async throws {
        let repository = try await dependency.resolve()
        try await repository.deleteCharacter(id)
    }

    func nearestCharacters(
        to embedding: [Float],
        count: Int
    ) async throws -> [(CharacterRecord, Float)] {
        let repository = try await dependency.resolve()
        return try await repository.nearestCharacters(
            to: embedding,
            count: count
        )
    }

    func replaceCharacterAssignments(
        _ assignments: [UUID: UInt64?]
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.replaceCharacterAssignments(assignments)
    }

    func replaceUnresolvedGroupAssignments(
        _ assignments: [UUID: UUID?]
    ) async throws {
        let repository = try await dependency.resolve()
        try await repository.replaceUnresolvedGroupAssignments(assignments)
    }

    func syncCursor() async throws -> PhotoSyncCursor? {
        let repository = try await dependency.resolve()
        return try await repository.syncCursor()
    }

    func saveSyncCursor(_ cursor: PhotoSyncCursor) async throws {
        let repository = try await dependency.resolve()
        try await repository.saveSyncCursor(cursor)
    }

    func resetAlbumDatabase(at cursor: PhotoSyncCursor) async throws {
        let repository = try await dependency.resolve()
        try await repository.resetAlbumDatabase(at: cursor)
    }
}
