import UIKit

protocol InferenceEngine: Sendable {
    func runtimeReport() async -> InferenceRuntimeReport
    func computePlanReports() async throws -> [ComputePlanReport]
    func detectHeads(in image: UIImage) async throws -> [HeadDetection]
    func crop(_ image: UIImage, to detection: HeadDetection) async throws -> UIImage
    func prepareEmbeddingInput(from croppedImage: UIImage) async throws -> [Float]
    func extractEmbedding(from input: [Float]) async throws -> [Float]
    func embedding(for image: UIImage, detection: HeadDetection) async throws -> [Float]
    func pairwiseDistances(for embeddings: [[Float]]) async throws -> [[Float]]
    func distances(query: [Float], candidates: [[Float]]) async throws -> [Float]
    func prepareBenchmarkModels() async throws
    func benchmarkComputeUnits() async -> BenchmarkComputeUnitReport
    func benchmarkDetection(in images: [UIImage]) async throws -> DetectionBenchmarkResult
    func benchmarkEmbeddings(
        for items: [BenchmarkEmbeddingItem]
    ) async throws -> EmbeddingBenchmarkResult
}

struct BenchmarkEmbeddingItem {
    let image: UIImage
    let detection: HeadDetection
}

struct DetectionBenchmarkResult: Sendable {
    let detectionsByImage: [[HeadDetection]]
    let measurements: [BenchmarkMeasurement]
}

struct EmbeddingBenchmarkResult: Sendable {
    let embeddings: [[Float]]
    let measurements: [BenchmarkMeasurement]
}

extension InferenceEngine {
    func computePlanReports() async throws -> [ComputePlanReport] { [] }

    func prepareBenchmarkModels() async throws {}

    func benchmarkComputeUnits() async -> BenchmarkComputeUnitReport {
        let runtime = await runtimeReport()
        return BenchmarkComputeUnitReport(
            detector: runtime.detector.displayName,
            embedding: runtime.featureExtractor.displayName
        )
    }

    func benchmarkDetection(in images: [UIImage]) async throws -> DetectionBenchmarkResult {
        let clock = ContinuousClock()
        let started = clock.now
        var detections: [[HeadDetection]] = []
        detections.reserveCapacity(images.count)
        for image in images {
            try Task.checkCancellation()
            detections.append(try await detectHeads(in: image))
        }
        return DetectionBenchmarkResult(
            detectionsByImage: detections,
            measurements: [
                BenchmarkMeasurement(
                    stage: .detection,
                    elapsedSeconds: Self.benchmarkSeconds(started.duration(to: clock.now)),
                    operationCount: images.count
                )
            ]
        )
    }

    func benchmarkEmbeddings(
        for items: [BenchmarkEmbeddingItem]
    ) async throws -> EmbeddingBenchmarkResult {
        let clock = ContinuousClock()
        let started = clock.now
        var embeddings: [[Float]] = []
        embeddings.reserveCapacity(items.count)
        for item in items {
            try Task.checkCancellation()
            embeddings.append(try await embedding(for: item.image, detection: item.detection))
        }
        return EmbeddingBenchmarkResult(
            embeddings: embeddings,
            measurements: [
                BenchmarkMeasurement(
                    stage: .embedding,
                    elapsedSeconds: Self.benchmarkSeconds(started.duration(to: clock.now)),
                    operationCount: items.count
                )
            ]
        )
    }

    private static func benchmarkSeconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds)
            + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }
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
    func replaceUnresolvedGroupAssignments(_ assignments: [UUID: UUID?]) async throws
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
    func startCachingImages(for assetIdentifiers: [String]) async
    func stopCachingImages(for assetIdentifiers: [String]) async
    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage?
    func createOrFetchAlbum(label: String, knownIdentifier: String?) async throws -> String
    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws
    func removeAssets(_ assetIdentifiers: Set<String>, fromAlbum identifier: String) async throws
    func existingAssetIdentifiers(_ identifiers: Set<String>) async -> Set<String>
    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) async
    func stopObservingChanges() async
}

extension PhotoLibraryService {
    func startCachingImages(for assetIdentifiers: [String]) async {}
    func stopCachingImages(for assetIdentifiers: [String]) async {}
}
