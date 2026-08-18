import Foundation
import UIKit

struct AssetAnalysisPipeline: Sendable {
    let inference: any InferenceEngine
    let photos: any PhotoLibraryService

    /// Detection produces bounded B1 windows independently while embedding
    /// consumes the resulting bounding boxes one at a time.
    func analyzeAssetWindows(
        _ assets: [PhotoAssetRecord],
        consume: @MainActor (AnalyzedAssetWindow) async throws -> Void
    ) async throws {
        let windows = assets.map { [$0] }
        guard !windows.isEmpty else { return }

        let detectedWindows = BoundedAsyncQueue<DetectedAssetWindow>(capacity: 2)
        let detectionTask = Task { [self] in
            let allIdentifiers = assets.map(\.id)
            await photos.startCachingImages(
                for: windows.prefix(2).flatMap { $0.map(\.id) }
            )
            for (index, window) in windows.enumerated() {
                if Task.isCancelled { break }
                let detected = await detectAssetWindow(window)
                await photos.stopCachingImages(for: window.map(\.id))
                if index + 2 < windows.count {
                    await photos.startCachingImages(
                        for: windows[index + 2].map(\.id)
                    )
                }
                if Task.isCancelled { break }
                await detectedWindows.send(detected)
            }
            await photos.stopCachingImages(for: allIdentifiers)
            await detectedWindows.finish()
        }

        var embeddingQueue = FIFOQueue<PendingEmbeddingWork>()
        var assetStates: [String: PendingAssetEmbeddingState] = [:]

        try await withTaskCancellationHandler {
            do {
                while let window = await detectedWindows.next() {
                    if Task.isCancelled {
                        detectionTask.cancel()
                        await detectedWindows.finish()
                        await detectionTask.value
                        return
                    }
                    let detectedByID = Dictionary(
                        uniqueKeysWithValues: window.detected.map { ($0.asset.id, $0) }
                    )
                    var immediateResults: [AnalyzedAsset] = []
                    for asset in window.requestedAssets {
                        if let failure = window.failures[asset.id] {
                            immediateResults.append(AnalyzedAsset(
                                asset: asset,
                                heads: [],
                                failure: failure
                            ))
                            continue
                        }
                        guard let detected = detectedByID[asset.id] else {
                            immediateResults.append(AnalyzedAsset(
                                asset: asset,
                                heads: [],
                                failure: AssetAnalysisFailure(
                                    AnalysisError.invalidModelOutput("캐릭터 찾기 결과 누락")
                                )
                            ))
                            continue
                        }
                        guard !detected.heads.isEmpty else {
                            immediateResults.append(AnalyzedAsset(
                                asset: asset,
                                heads: [],
                                failure: nil
                            ))
                            continue
                        }

                        assetStates[asset.id] = PendingAssetEmbeddingState(
                            asset: asset,
                            heads: detected.heads,
                            remainingEmbeddingCount: detected.heads.count
                        )
                        embeddingQueue.append(contentsOf: detected.heads.enumerated().map {
                            PendingEmbeddingWork(
                                assetIdentifier: asset.id,
                                headIndex: $0.offset,
                                image: detected.image,
                                detection: $0.element
                            )
                        })
                    }

                    try await consume(AnalyzedAssetWindow(
                        assets: immediateResults
                    ))

                    while let nextWork = embeddingQueue.popFirst() {
                        try Task.checkCancellation()
                        let work = [nextWork]
                        let outcome = await embedPendingWork(work)
                        let completed = applyEmbeddingOutcome(
                            outcome,
                            assetStates: &assetStates,
                            embeddingQueue: &embeddingQueue
                        )
                        try await consume(AnalyzedAssetWindow(
                            assets: completed
                        ))
                    }
                }

                await detectionTask.value
            } catch {
                detectionTask.cancel()
                await detectedWindows.finish()
                await detectionTask.value
                throw error
            }
        } onCancel: {
            detectionTask.cancel()
        }
    }

    func detectAssetWindow(
        _ assets: [PhotoAssetRecord]
    ) async -> DetectedAssetWindow {
        var loaded: [(asset: PhotoAssetRecord, image: UIImage)] = []
        var failures: [String: AssetAnalysisFailure] = [:]

        for asset in assets {
            if Task.isCancelled { break }
            do {
                let image = try await photos.image(for: asset.id)
                loaded.append((asset, image))
            } catch {
                failures[asset.id] = AssetAnalysisFailure(error)
            }
        }

        var detected: [DetectedAsset] = []
        for loadedAsset in loaded {
            if Task.isCancelled { break }
            do {
                let heads = try await inference.detectHeads(in: loadedAsset.image)
                    let assetHeads = heads.map { head in
                        HeadDetection(
                            id: head.id,
                            assetIdentifier: loadedAsset.asset.id,
                            box: head.box,
                            confidence: head.confidence,
                            embedding: []
                        )
                    }
                    detected.append(DetectedAsset(
                        asset: loadedAsset.asset,
                        image: loadedAsset.image,
                        heads: assetHeads
                    ))
            } catch {
                failures[loadedAsset.asset.id] = AssetAnalysisFailure(error)
            }
        }

        return DetectedAssetWindow(
            requestedAssets: assets,
            detected: detected,
            failures: failures
        )
    }

    func embedPendingWork(
        _ work: [PendingEmbeddingWork]
    ) async -> PendingEmbeddingOutcome {
        do {
            var embeddings: [[Float]] = []
            embeddings.reserveCapacity(work.count)
            for item in work {
                embeddings.append(
                    try await inference.embedding(
                        for: item.image,
                        detection: item.detection
                    )
                )
            }
            return PendingEmbeddingOutcome(
                work: work,
                embeddings: embeddings,
                failure: nil
            )
        } catch {
            return PendingEmbeddingOutcome(
                work: work,
                embeddings: [],
                failure: AssetAnalysisFailure(error)
            )
        }
    }

    func applyEmbeddingOutcome(
        _ outcome: PendingEmbeddingOutcome,
        assetStates: inout [String: PendingAssetEmbeddingState],
        embeddingQueue: inout FIFOQueue<PendingEmbeddingWork>
    ) -> [AnalyzedAsset] {
        if let failure = outcome.failure {
            let failedIdentifiers = Set(outcome.work.map(\.assetIdentifier))
            embeddingQueue.removeAll {
                failedIdentifiers.contains($0.assetIdentifier)
            }
            return failedIdentifiers.compactMap { identifier in
                guard let state = assetStates.removeValue(forKey: identifier) else {
                    return nil
                }
                return AnalyzedAsset(
                    asset: state.asset,
                    heads: [],
                    failure: failure
                )
            }
        }

        var touchedIdentifiers: [String] = []
        for (item, embedding) in zip(outcome.work, outcome.embeddings) {
            guard var state = assetStates[item.assetIdentifier] else { continue }
            var head = state.heads[item.headIndex]
            head.embedding = embedding
            state.heads[item.headIndex] = head
            state.remainingEmbeddingCount -= 1
            assetStates[item.assetIdentifier] = state
            if !touchedIdentifiers.contains(item.assetIdentifier) {
                touchedIdentifiers.append(item.assetIdentifier)
            }
        }
        return touchedIdentifiers.compactMap { identifier in
            guard let state = assetStates[identifier],
                  state.remainingEmbeddingCount == 0 else {
                return nil
            }
            assetStates.removeValue(forKey: identifier)
            return AnalyzedAsset(
                asset: state.asset,
                heads: state.heads,
                failure: nil
            )
        }
    }
}
