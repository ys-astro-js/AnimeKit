import UIKit

protocol InferenceEngine: Sendable {
    func runtimeReport() async -> InferenceRuntimeReport
    func detectHeads(in image: UIImage) async throws -> [HeadDetection]
    func crop(_ image: UIImage, to detection: HeadDetection) async throws -> UIImage
    func prepareEmbeddingInput(from croppedImage: UIImage) async throws -> [Float]
    func extractEmbedding(from input: [Float]) async throws -> [Float]
    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float]
    func pairwiseDistances(for embeddings: [[Float]]) async throws -> [[Float]]
    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float]
}

protocol ClusteringService: Sendable {
    func cluster(heads: [HeadDetection], distances: [[Float]]) throws -> [ClusterResult]
}

protocol CharacterRepository: Sendable {
    func savePhoto(_ photo: PhotoAssetRecord) async throws
    func replaceHeads(for assetIdentifier: String, with heads: [HeadDetection]) async throws -> Set<UInt64>
    func saveCharacters(_ characters: [CharacterRecord]) async throws -> [CharacterRecord]
    func allCharacters() async throws -> [CharacterRecord]
    func allHeads() async throws -> [HeadDetection]
    func allPhotos() async throws -> [PhotoAssetRecord]
    func processedAssetIdentifiers() async throws -> Set<String>
    func needsProcessing(_ photo: PhotoAssetRecord) async throws -> Bool
    func removeAssets(_ identifiers: Set<String>) async throws -> Set<UInt64>
    func deleteUnassignedHeads(_ identifiers: Set<UUID>) async throws
    func resetUnassignedAnalysis() async throws -> Int
    func deleteCharacter(_ id: UInt64) async throws
    func nearestCharacters(to embedding: [Float], count: Int) async throws -> [(CharacterRecord, Float)]
    func replaceCharacterAssignments(_ assignments: [UUID: UInt64?]) async throws
    func saveAnalysisRun(_ run: AnalysisRunRecord) async throws -> AnalysisRunRecord
    func latestAnalysisRun() async throws -> AnalysisRunRecord?
}

protocol PhotoLibraryService: Sendable {
    func authorizationStatus() async -> PhotoLibraryAccess
    func requestFullAccess() async -> PhotoLibraryAccess
    func newestAssets(limit: Int, createdAfter: Date?) async throws -> [PhotoAssetRecord]
    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord]
    func assetIdentifiers(_ identifiers: Set<String>, createdAfter: Date) async -> Set<String>
    func image(for assetIdentifier: String) async throws -> UIImage
    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage?
    func createOrFetchAlbum(label: String, knownIdentifier: String?) async throws -> String
    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws
    func removeAssets(_ assetIdentifiers: Set<String>, fromAlbum identifier: String) async throws
    func existingAssetIdentifiers(_ identifiers: Set<String>) async -> Set<String>
    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) async
    func stopObservingChanges() async
}
