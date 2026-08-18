import CoreGraphics
import UIKit
import XCTest
@testable import AnimeKit

@MainActor
final class AssetAnalysisPipelineTests: XCTestCase {
    func testEmptyPipelineProducesNoWindows() async throws {
        let inference = PipelineInferenceSpy()
        let photos = PipelinePhotoLibrary()
        let pipeline = AssetAnalysisPipeline(inference: inference, photos: photos)
        var consumedWindowCount = 0

        try await pipeline.analyzeAssetWindows([]) { _ in
            consumedWindowCount += 1
        }

        let inferenceEvents = await inference.events()
        XCTAssertEqual(consumedWindowCount, 0)
        XCTAssertTrue(inferenceEvents.isEmpty)
    }

    func testPipelinePreservesAssetOrderAndPartialFailures() async throws {
        let inference = PipelineInferenceSpy()
        let photos = PipelinePhotoLibrary(failingIdentifiers: ["failed"])
        let pipeline = AssetAnalysisPipeline(inference: inference, photos: photos)
        let assets = ["first", "failed", "second"].map {
            PhotoAssetRecord(id: $0, modificationDate: nil, state: .pending)
        }
        var analyzed: [AnalyzedAsset] = []

        try await pipeline.analyzeAssetWindows(assets) { window in
            analyzed.append(contentsOf: window.assets)
        }

        XCTAssertEqual(analyzed.map(\.asset.id), ["first", "failed", "second"])
        XCTAssertNil(analyzed[0].failure)
        XCTAssertEqual(analyzed[0].heads.first?.embedding, basisEmbedding(at: 0))
        XCTAssertTrue(analyzed[1].failure?.isImageUnavailable == true)
        XCTAssertNil(analyzed[2].failure)
        XCTAssertEqual(analyzed[2].heads.first?.embedding, basisEmbedding(at: 1))
        let embeddingCallCount = await inference.embeddingCallCount()
        let stoppedImageIdentifiers = await photos.stoppedImageIdentifiers()
        XCTAssertEqual(embeddingCallCount, 2)
        XCTAssertEqual(
            stoppedImageIdentifiers,
            ["first", "failed", "second"]
        )
    }

    func testConsumerFailureTerminatesProducerAndReleasesCaching() async {
        let inference = PipelineInferenceSpy()
        let photos = PipelinePhotoLibrary()
        let pipeline = AssetAnalysisPipeline(inference: inference, photos: photos)
        let assets = ["first", "second", "third"].map {
            PhotoAssetRecord(id: $0, modificationDate: nil, state: .pending)
        }

        do {
            try await pipeline.analyzeAssetWindows(assets) { _ in
                throw PipelineTestError.consumerStopped
            }
            XCTFail("소비자 오류가 전달되어야 합니다.")
        } catch PipelineTestError.consumerStopped {
        } catch {
            XCTFail("예상하지 못한 오류: \(error)")
        }

        let stoppedImageIdentifiers = await photos.stoppedImageIdentifiers()
        XCTAssertEqual(Set(stoppedImageIdentifiers), Set(assets.map(\.id)))
    }

    func testCancellingPipelineCancelsDetectionProducer() async {
        let inference = CancellablePipelineInference()
        let photos = PipelinePhotoLibrary()
        let pipeline = AssetAnalysisPipeline(inference: inference, photos: photos)
        let asset = PhotoAssetRecord(
            id: "cancelled",
            modificationDate: nil,
            state: .pending
        )
        let task = Task {
            try await pipeline.analyzeAssetWindows([asset]) { _ in }
        }
        while !(await inference.hasStartedDetection()) {
            await Task.yield()
        }

        task.cancel()
        _ = try? await task.value

        let detectionWasCancelled = await inference.detectionWasCancelled()
        let stoppedImageIdentifiers = await photos.stoppedImageIdentifiers()
        XCTAssertTrue(detectionWasCancelled)
        XCTAssertEqual(stoppedImageIdentifiers, [asset.id])
    }

    func testBoundedQueueFinishResumesBlockedProducerAndEndsStream() async {
        let queue = BoundedAsyncQueue<Int>(capacity: 1)
        await queue.send(1)
        let blockedProducer = Task {
            await queue.send(2)
        }
        await Task.yield()

        await queue.finish()
        await blockedProducer.value

        let first = await queue.next()
        let end = await queue.next()
        XCTAssertEqual(first, 1)
        XCTAssertNil(end)
    }
}

private enum PipelineTestError: Error {
    case consumerStopped
}

private actor PipelineInferenceSpy: InferenceEngine {
    private var eventLog: [String] = []
    private var nextEmbeddingIndex = 0

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        eventLog.append("detect")
        return [
            HeadDetection(
                id: UUID(),
                assetIdentifier: "ignored-by-pipeline",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: []
            ),
        ]
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        eventLog.append("embed")
        defer { nextEmbeddingIndex += 1 }
        return basisEmbedding(at: nextEmbeddingIndex)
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

    func events() -> [String] { eventLog }
    func embeddingCallCount() -> Int { eventLog.count { $0 == "embed" } }
}

private actor CancellablePipelineInference: InferenceEngine {
    private var didStartDetection = false
    private var didCancelDetection = false

    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        didStartDetection = true
        do {
            try await Task.sleep(for: .seconds(1))
            return []
        } catch is CancellationError {
            didCancelDetection = true
            throw CancellationError()
        }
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

    func hasStartedDetection() -> Bool { didStartDetection }
    func detectionWasCancelled() -> Bool { didCancelDetection }
}

private actor PipelinePhotoLibrary: PhotoLibraryService {
    private let failingIdentifiers: Set<String>
    private var stoppedIdentifiers: [String] = []

    init(failingIdentifiers: Set<String> = []) {
        self.failingIdentifiers = failingIdentifiers
    }

    func authorizationStatus() async -> PhotoLibraryAccess { .full }
    func requestFullAccess() async -> PhotoLibraryAccess { .full }
    func assetsCreated(after cursor: PhotoSyncCursor) async throws -> [PhotoAssetRecord] { [] }
    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord] { [] }
    func assetDetails(identifiers: [String]) async throws -> [PhotoAssetDetails] { [] }

    func image(for assetIdentifier: String) async throws -> UIImage {
        guard !failingIdentifiers.contains(assetIdentifier) else {
            throw AnalysisError.imageUnavailable
        }
        return UIImage()
    }

    func startCachingImages(for assetIdentifiers: [String]) async {}

    func stopCachingImages(for assetIdentifiers: [String]) async {
        for identifier in assetIdentifiers where !stoppedIdentifiers.contains(identifier) {
            stoppedIdentifiers.append(identifier)
        }
    }

    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage? { nil }
    func createOrFetchAlbum(label: String, knownIdentifier: String?) async throws -> String { label }
    func renameAlbum(_ identifier: String, to label: String) async throws {}
    func deleteAlbum(_ identifier: String) async throws {}
    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws {}
    func removeAssets(_ assetIdentifiers: Set<String>, fromAlbum identifier: String) async throws {}
    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {}

    func existingAssetIdentifiers(
        _ identifiers: Set<String>
    ) async throws -> Set<String> {
        identifiers
    }

    func startObservingChanges(
        _ handler: @escaping @Sendable () -> Void
    ) async {}

    func stopObservingChanges() async {}
    func stoppedImageIdentifiers() -> [String] { stoppedIdentifiers }
}
