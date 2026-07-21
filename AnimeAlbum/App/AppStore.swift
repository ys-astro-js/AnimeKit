import Foundation
import OSLog
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var access: PhotoLibraryAccess = .notDetermined
    @Published private(set) var progress = AnalysisProgress()
    @Published private(set) var currentAnalysisHeads: [HeadDetection] = []
    @Published private(set) var isSyncing = false
    @Published private(set) var syncProgress = AnalysisProgress()
    @Published private(set) var currentSyncHeads: [HeadDetection] = []
    @Published private(set) var currentSyncClassifications: [LiveHeadClassification] = []
    @Published private(set) var syncResults: [LiveAssetClassificationResult] = []
    @Published private(set) var heads: [HeadDetection] = []
    @Published private(set) var clusters: [ClusterResult] = []
    @Published private(set) var characters: [CharacterRecord] = []
    @Published private(set) var photoRecords: [PhotoAssetRecord] = []
    @Published var selectedClusterIDs = Set<Int>()
    @Published var selectedHeadIDs = Set<UUID>()
    @Published private(set) var isAnalyzing = false
    @Published private(set) var isPublishing = false
    @Published private(set) var publishingStatus = ""
    @Published private(set) var isRematching = false
    @Published private(set) var isReclustering = false
    @Published private(set) var isDiscardingClusters = false
    @Published private(set) var isResettingReview = false
    @Published var errorMessage: String?
    @Published private(set) var lastAnalysisSeconds: TimeInterval?
    @Published private(set) var latestRun: AnalysisRunRecord?
    @Published private(set) var runtimeReport: InferenceRuntimeReport?
    @Published private(set) var isLoadingComputePlan = false
    @Published private(set) var computePlanReports: [ComputePlanReport] = []
    @Published private(set) var isBenchmarking = false
    @Published private(set) var benchmarkProgress = BenchmarkProgress()
    @Published private(set) var benchmarkReport: BenchmarkReport?
    @Published private(set) var benchmarkLiveResourceUsage: BenchmarkResourceUsage?
    @Published private(set) var benchmarkElapsedSeconds: TimeInterval = 0

    private let inference: any InferenceEngine
    private let clustering: any ClusteringService
    private let repository: any CharacterRepository
    let photos: any PhotoLibraryService
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeAlbum",
        category: "AlbumPublishing"
    )
    private let syncLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeAlbum",
        category: "PhotoSync"
    )
    private var benchmarkTask: Task<Void, Never>?

    init(
        inference: any InferenceEngine,
        clustering: any ClusteringService,
        repository: any CharacterRepository,
        photos: any PhotoLibraryService
    ) {
        self.inference = inference
        self.clustering = clustering
        self.repository = repository
        self.photos = photos
    }

    var unresolvedHeads: [HeadDetection] {
        characters.isEmpty ? [] : heads.filter { $0.characterID == nil }
    }

    var isReviewBusy: Bool {
        isAnalyzing || isPublishing || isSyncing || isRematching || isReclustering || isDiscardingClusters || isResettingReview || isBenchmarking || isLoadingComputePlan
    }

    func start() async {
        access = await photos.authorizationStatus()
        runtimeReport = await inference.runtimeReport()
        await reloadPersistedData()
        await photos.startObservingChanges { [weak self] in
            Task { @MainActor in await self?.syncNewAssets() }
        }
        if access == .full, !characters.isEmpty { await syncNewAssets() }
    }

    func requestAccess() async {
        access = await photos.requestFullAccess()
        if access == .full { await syncNewAssets() }
    }

    func loadComputePlanReports() async {
        guard !isReviewBusy else { return }
        isLoadingComputePlan = true
        computePlanReports = []
        errorMessage = nil
        defer { isLoadingComputePlan = false }
        do {
            computePlanReports = try await inference.computePlanReports()
        } catch {
            errorMessage = "Compute Plan 확인 실패: \(error.localizedDescription)"
        }
    }

    func startBenchmark(assetIdentifiers: [String]) {
        guard access == .full, !assetIdentifiers.isEmpty, !isReviewBusy else {
            if access != .full { errorMessage = AnalysisError.fullPhotoAccessRequired.localizedDescription }
            return
        }
        isBenchmarking = true
        benchmarkProgress = BenchmarkProgress()
        benchmarkReport = nil
        benchmarkLiveResourceUsage = nil
        benchmarkElapsedSeconds = 0
        errorMessage = nil
        benchmarkTask = Task { [weak self] in
            await self?.runBenchmark(
                assetIdentifiers: assetIdentifiers
            )
        }
    }

    func cancelBenchmark() {
        benchmarkTask?.cancel()
    }

    private func runBenchmark(assetIdentifiers: [String]) async {
        defer {
            isBenchmarking = false
            benchmarkProgress = BenchmarkProgress()
            benchmarkTask = nil
        }

        do {
            let clock = ContinuousClock()
            let resourceSampler = BenchmarkResourceSampler()
            resourceSampler.start()
            var resourceSamplerStopped = false
            let liveStarted = clock.now
            let liveResourceTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, let self else { break }
                    self.benchmarkLiveResourceUsage = resourceSampler.currentUsage()
                    self.benchmarkElapsedSeconds = Self.seconds(
                        liveStarted.duration(to: clock.now)
                    )
                }
            }
            defer {
                liveResourceTask.cancel()
                if !resourceSamplerStopped {
                    Task { _ = await resourceSampler.stop() }
                }
            }

            var measurementsByStage: [BenchmarkStage: BenchmarkMeasurement] = [:]
            func accumulate(_ measurements: [BenchmarkMeasurement]) {
                for measurement in measurements {
                    let previous = measurementsByStage[measurement.stage]
                    measurementsByStage[measurement.stage] = BenchmarkMeasurement(
                        stage: measurement.stage,
                        elapsedSeconds: (previous?.elapsedSeconds ?? 0)
                            + measurement.elapsedSeconds,
                        operationCount: (previous?.operationCount ?? 0)
                            + measurement.operationCount
                    )
                }
            }

            benchmarkProgress = BenchmarkProgress(
                label: "모델 및 데이터 준비 중"
            )
            let setupStarted = clock.now
            try await inference.prepareBenchmarkModels()
            let benchmarkComputeUnits = await inference.benchmarkComputeUnits()
            let assets = try await photos.assets(identifiers: assetIdentifiers)
            try Task.checkCancellation()
            guard !assets.isEmpty else { throw AnalysisError.imageUnavailable }
            accumulate([
                BenchmarkMeasurement(
                    stage: .setup,
                    elapsedSeconds: Self.seconds(setupStarted.duration(to: clock.now)),
                    operationCount: 0
                )
            ])
            let pipelineStarted = clock.now

            var imageLoadingSeconds: TimeInterval = 0
            var imageLoadingCount = 0
            var detections: [HeadDetection] = []
            var embeddedHeads: [HeadDetection] = []
            benchmarkProgress = BenchmarkProgress(
                stage: .detection,
                label: "검출·임베딩 파이프라인 처리 중",
                completed: 0,
                total: assets.count
            )
            var processedAssets = 0
            try await analyzeAssetWindows(assets) { window in
                accumulate(window.detectionMeasurements)
                accumulate(window.embeddingMeasurements)
                imageLoadingSeconds += window.imageLoadingSeconds
                imageLoadingCount += window.imageLoadingCount
                for result in window.assets {
                    if let failure = result.failure {
                        if failure.isImageUnavailable {
                            throw AnalysisError.imageUnavailable
                        }
                        throw AnalysisError.invalidModelOutput(failure.message)
                    }
                    detections.append(contentsOf: result.heads.map { head in
                        var detection = head
                        detection.embedding = []
                        return detection
                    })
                    embeddedHeads.append(contentsOf: result.heads)
                    processedAssets += 1
                }
                benchmarkProgress.completed = processedAssets
                benchmarkLiveResourceUsage = resourceSampler.currentUsage()
                await Task.yield()
            }

            try Task.checkCancellation()
            benchmarkProgress = BenchmarkProgress(
                stage: .clustering,
                label: "클러스터링 중",
                completed: 0,
                total: 1
            )
            let clusteringStarted = clock.now
            let distances = try await inference.pairwiseDistances(for: embeddedHeads.map(\.embedding))
            let benchmarkClusters = try clustering.cluster(heads: embeddedHeads, distances: distances)
            let clusteringSeconds = Self.seconds(clusteringStarted.duration(to: clock.now))
            benchmarkProgress.completed = 1
            accumulate([
                BenchmarkMeasurement(
                    stage: .clustering,
                    elapsedSeconds: clusteringSeconds,
                    operationCount: embeddedHeads.count
                )
            ])

            accumulate([
                BenchmarkMeasurement(
                    stage: .imageLoading,
                    elapsedSeconds: imageLoadingSeconds,
                    operationCount: imageLoadingCount
                )
            ])
            let totalElapsedSeconds = Self.seconds(
                pipelineStarted.duration(to: clock.now)
            )
            let measuredSeconds = measurementsByStage.values.reduce(0) {
                $1.stage == .setup ? $0 : $0 + $1.elapsedSeconds
            }
            let overheadSeconds = max(0, totalElapsedSeconds - measuredSeconds)
            accumulate([
                BenchmarkMeasurement(
                    stage: .pipelineOverhead,
                    elapsedSeconds: overheadSeconds,
                    operationCount: 0
                )
            ])
            let measurements = BenchmarkStage.allCases.compactMap {
                measurementsByStage[$0]
            }
            let resourceUsage = await resourceSampler.stop()
            resourceSamplerStopped = true
            liveResourceTask.cancel()
            benchmarkLiveResourceUsage = resourceUsage
            benchmarkElapsedSeconds = totalElapsedSeconds

            benchmarkReport = BenchmarkReport(
                imageCount: assets.count,
                detectionCount: detections.count,
                clusterCount: benchmarkClusters.count,
                computeUnits: benchmarkComputeUnits,
                totalElapsedSeconds: totalElapsedSeconds,
                measurements: measurements,
                resourceUsage: resourceUsage
            )
        } catch is CancellationError {
            return
        } catch {
            errorMessage = "벤치마크 실패: \(error.localizedDescription)"
        }
    }

    /// Detection produces bounded B1 windows independently while embedding
    /// consumes the resulting bounding boxes one at a time.
    private func analyzeAssetWindows(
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

        var embeddingQueue: [PendingEmbeddingWork] = []
        var assetStates: [String: PendingAssetEmbeddingState] = [:]

        do {
            while let window = await detectedWindows.next() {
                try Task.checkCancellation()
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
                                AnalysisError.invalidModelOutput("검출 결과 누락")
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
                    assets: immediateResults,
                    detectionMeasurements: window.detectionMeasurements,
                    embeddingMeasurements: [],
                    imageLoadingSeconds: window.imageLoadingSeconds,
                    imageLoadingCount: window.imageLoadingCount
                ))

                while !embeddingQueue.isEmpty {
                    let work = [embeddingQueue.removeFirst()]
                    let outcome = await embedPendingWork(work)
                    let completed = applyEmbeddingOutcome(
                        outcome,
                        assetStates: &assetStates,
                        embeddingQueue: &embeddingQueue
                    )
                    try await consume(AnalyzedAssetWindow(
                        assets: completed,
                        detectionMeasurements: [],
                        embeddingMeasurements: outcome.measurements,
                        imageLoadingSeconds: 0,
                        imageLoadingCount: 0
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
    }

    private func detectAssetWindow(
        _ assets: [PhotoAssetRecord]
    ) async -> DetectedAssetWindow {
        let clock = ContinuousClock()
        var loaded: [(asset: PhotoAssetRecord, image: UIImage)] = []
        var failures: [String: AssetAnalysisFailure] = [:]
        var imageLoadingSeconds: TimeInterval = 0
        var imageLoadingCount = 0

        for asset in assets {
            do {
                try Task.checkCancellation()
                let started = clock.now
                let image = try await photos.image(for: asset.id)
                imageLoadingSeconds += Self.seconds(started.duration(to: clock.now))
                imageLoadingCount += 1
                loaded.append((asset, image))
            } catch {
                failures[asset.id] = AssetAnalysisFailure(error)
            }
        }

        var detected: [DetectedAsset] = []
        var measurements: [BenchmarkMeasurement] = []
        if !loaded.isEmpty {
            do {
                let result = try await inference.benchmarkDetection(
                    in: loaded.map(\.image)
                )
                guard result.detectionsByImage.count == loaded.count else {
                    throw AnalysisError.invalidModelOutput("검출 결과 이미지 수")
                }
                measurements = result.measurements
                for (loadedAsset, heads) in zip(loaded, result.detectionsByImage) {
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
                }
            } catch {
                for item in loaded {
                    failures[item.asset.id] = AssetAnalysisFailure(error)
                }
            }
        }

        return DetectedAssetWindow(
            requestedAssets: assets,
            detected: detected,
            failures: failures,
            detectionMeasurements: measurements,
            imageLoadingSeconds: imageLoadingSeconds,
            imageLoadingCount: imageLoadingCount
        )
    }

    private func embedPendingWork(
        _ work: [PendingEmbeddingWork]
    ) async -> PendingEmbeddingOutcome {
        do {
            let result = try await inference.benchmarkEmbeddings(
                for: work.map {
                    BenchmarkEmbeddingItem(
                        image: $0.image,
                        detection: $0.detection
                    )
                }
            )
            guard result.embeddings.count == work.count else {
                throw AnalysisError.invalidModelOutput("임베딩 결과 수")
            }
            return PendingEmbeddingOutcome(
                work: work,
                embeddings: result.embeddings,
                measurements: result.measurements,
                failure: nil
            )
        } catch {
            return PendingEmbeddingOutcome(
                work: work,
                embeddings: [],
                measurements: [],
                failure: AssetAnalysisFailure(error)
            )
        }
    }

    private func applyEmbeddingOutcome(
        _ outcome: PendingEmbeddingOutcome,
        assetStates: inout [String: PendingAssetEmbeddingState],
        embeddingQueue: inout [PendingEmbeddingWork]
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

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }

    func startInitialAnalysis(assetIdentifiers: [String]? = nil) async {
        guard access == .full, !isReviewBusy else {
            if access != .full { errorMessage = AnalysisError.fullPhotoAccessRequired.localizedDescription }
            return
        }
        isAnalyzing = true
        errorMessage = nil
        currentAnalysisHeads = []
        let started = Date()
        defer {
            isAnalyzing = false
            currentAnalysisHeads = []
            progress.currentAssetIdentifier = nil
            lastAnalysisSeconds = Date().timeIntervalSince(started)
        }
        do {
            try await reconcileDeletedAssets()
            let assets: [PhotoAssetRecord]
            if let assetIdentifiers {
                assets = try await photos.assets(identifiers: assetIdentifiers)
            } else {
                assets = try await photos.newestAssets(
                    limit: AppConstants.maximumInitialAssets,
                    createdAfter: nil
                )
            }
            let pending = try await pendingAssets(from: assets)
            progress = AnalysisProgress(total: pending.count)
            latestRun = try await repository.saveAnalysisRun(AnalysisRunRecord(
                startedAt: started,
                finishedAt: nil,
                modelVersion: AppConstants.modelVersion,
                progress: progress
            ))
            try await inference.prepareBenchmarkModels()
            try await analyzeAssetWindows(pending) { window in
                for result in window.assets {
                    progress.currentAssetIdentifier = result.asset.id
                    currentAnalysisHeads = result.heads
                    if let failure = result.failure {
                        let state: ProcessingState = failure.isImageUnavailable
                            ? .skippedCloudOnly
                            : .failed
                        try? await repository.savePhoto(PhotoAssetRecord(
                            id: result.asset.id,
                            modificationDate: result.asset.modificationDate,
                            state: state,
                            errorMessage: failure.message
                        ))
                        if failure.isImageUnavailable {
                            progress.skipped += 1
                        } else {
                            progress.failed += 1
                        }
                    } else {
                        _ = try await repository.replaceHeads(
                            for: result.asset.id,
                            with: result.heads
                        )
                        try await repository.savePhoto(PhotoAssetRecord(
                            id: result.asset.id,
                            modificationDate: result.asset.modificationDate,
                            state: .processed
                        ))
                        progress.processed += 1
                    }
                    await checkpointAnalysisRun()
                    await Task.yield()
                }
            }
            heads = try await repository.allHeads()
            let unassigned = heads.filter { $0.characterID == nil && $0.embedding.count == AppConstants.embeddingDimensions }
            if !unassigned.isEmpty {
                let distances = try await inference.pairwiseDistances(for: unassigned.map(\.embedding))
                clusters = try clustering.cluster(heads: unassigned, distances: distances)
            }
            progress.currentAssetIdentifier = nil
            latestRun?.finishedAt = Date()
            latestRun?.progress = progress
            if let latestRun { self.latestRun = try await repository.saveAnalysisRun(latestRun) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setLabel(_ label: String, clusterID: Int) {
        guard let index = clusters.firstIndex(where: { $0.id == clusterID }) else { return }
        clusters[index].label = label
    }

    func mergeSelectedClusters() async {
        let selected = clusters.filter { selectedClusterIDs.contains($0.id) }
        guard selected.count >= 2 else { return }
        let selectedHeadIDs = Set(selected.flatMap(\.headIDs))
        let selectedHeads = heads.filter { selectedHeadIDs.contains($0.id) }
        guard !selectedHeads.isEmpty else { return }
        do {
            let distances = try await inference.pairwiseDistances(for: selectedHeads.map(\.embedding))
            let medoid = VectorMath.medoidIndex(in: Array(selectedHeads.indices), distances: distances)
            let merged = ClusterResult(
                id: selected.map(\.id).min()!,
                label: selected.first(where: { !$0.label.isEmpty })?.label ?? "",
                headIDs: selectedHeads.map(\.id),
                representativeHeadID: selectedHeads[medoid].id,
                mergedEmbedding: VectorMath.mergeCCIP(selectedHeads.map(\.embedding))
            )
            clusters.removeAll { selectedClusterIDs.contains($0.id) }
            clusters.append(merged)
            clusters.sort { $0.id < $1.id }
            selectedClusterIDs.removeAll()
        } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult
    func discardClusters(_ clusterIDs: Set<Int>) async -> Int {
        guard !clusterIDs.isEmpty, !isReviewBusy else { return 0 }
        let discardedClusters = clusters.filter { clusterIDs.contains($0.id) }
        let discardedHeadIDs = Set(discardedClusters.flatMap(\.headIDs))
        guard !discardedHeadIDs.isEmpty else { return 0 }
        isDiscardingClusters = true
        errorMessage = nil
        defer { isDiscardingClusters = false }

        do {
            try await repository.deleteUnassignedHeads(discardedHeadIDs)
            clusters.removeAll { clusterIDs.contains($0.id) }
            heads.removeAll { discardedHeadIDs.contains($0.id) }
            selectedClusterIDs.subtract(clusterIDs)
            selectedHeadIDs.subtract(discardedHeadIDs)
            return discardedClusters.count
        } catch {
            errorMessage = error.localizedDescription
            return 0
        }
    }

    func rematchUnlabeledClusters(threshold: Float) async -> Int {
        guard !isReviewBusy else { return 0 }
        let labeled = clusters.filter { !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let unlabeled = clusters.filter { $0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !labeled.isEmpty, !unlabeled.isEmpty else { return 0 }
        isRematching = true
        defer { isRematching = false }

        do {
            let headMap = Dictionary(uniqueKeysWithValues: heads.map { ($0.id, $0) })
            var vectors = labeled.map(\.mergedEmbedding)
            var probeIndices: [(clusterID: Int, merged: Int, medoid: Int)] = []
            for cluster in unlabeled {
                guard let medoidEmbedding = headMap[cluster.representativeHeadID]?.embedding else { continue }
                let mergedIndex = vectors.count
                vectors.append(cluster.mergedEmbedding)
                let medoidIndex = vectors.count
                vectors.append(medoidEmbedding)
                probeIndices.append((cluster.id, mergedIndex, medoidIndex))
            }
            guard !probeIndices.isEmpty else { return 0 }

            let distanceMatrix = try await inference.pairwiseDistances(for: vectors)
            guard !Task.isCancelled else { return 0 }
            var targetBySource: [Int: Int] = [:]
            for probe in probeIndices {
                var bestTarget: Int?
                var bestDistance = Float.infinity
                for referenceIndex in labeled.indices {
                    let distance = min(
                        distanceMatrix[probe.merged][referenceIndex],
                        distanceMatrix[probe.medoid][referenceIndex]
                    )
                    if distance < bestDistance {
                        bestDistance = distance
                        bestTarget = labeled[referenceIndex].id
                    }
                }
                if bestDistance <= threshold, let bestTarget {
                    targetBySource[probe.clusterID] = bestTarget
                }
            }
            guard !targetBySource.isEmpty else { return 0 }

            var updated = clusters
            for targetID in Set(targetBySource.values) {
                guard let targetIndex = updated.firstIndex(where: { $0.id == targetID }) else { continue }
                let sourceIDs = Set(targetBySource.compactMap { $0.value == targetID ? $0.key : nil })
                let appendedHeadIDs = updated
                    .filter { sourceIDs.contains($0.id) }
                    .flatMap(\.headIDs)
                let memberIDs = Set(updated[targetIndex].headIDs + appendedHeadIDs)
                let members = heads.filter { memberIDs.contains($0.id) }
                guard !members.isEmpty else { continue }
                let memberDistances = try await inference.pairwiseDistances(for: members.map(\.embedding))
                let medoid = VectorMath.medoidIndex(in: Array(members.indices), distances: memberDistances)
                updated[targetIndex].headIDs = members.map(\.id)
                updated[targetIndex].representativeHeadID = members[medoid].id
                updated[targetIndex].mergedEmbedding = VectorMath.mergeCCIP(members.map(\.embedding))
            }
            let matchedSourceIDs = Set(targetBySource.keys)
            updated.removeAll { matchedSourceIDs.contains($0.id) }
            updated.sort { $0.id < $1.id }
            clusters = updated
            selectedClusterIDs.subtract(matchedSourceIDs)
            return matchedSourceIDs.count
        } catch {
            errorMessage = error.localizedDescription
            return 0
        }
    }

    func reclusterUnassignedHeads() async -> Int {
        guard !isReviewBusy else { return clusters.count }
        isReclustering = true
        errorMessage = nil
        defer { isReclustering = false }

        do {
            heads = try await repository.allHeads()
            let unassigned = heads.filter {
                $0.characterID == nil && $0.embedding.count == AppConstants.embeddingDimensions
            }
            selectedClusterIDs.removeAll()
            selectedHeadIDs.removeAll()
            guard !unassigned.isEmpty else {
                clusters = []
                return 0
            }
            let distances = try await inference.pairwiseDistances(for: unassigned.map(\.embedding))
            guard !Task.isCancelled else { return clusters.count }
            clusters = try clustering.cluster(heads: unassigned, distances: distances)
            return clusters.count
        } catch {
            errorMessage = error.localizedDescription
            return clusters.count
        }
    }

    func resetCurrentReviewAnalysis() async -> Int {
        guard !isReviewBusy else { return 0 }
        isResettingReview = true
        errorMessage = nil
        defer { isResettingReview = false }

        do {
            let removedHeadCount = try await repository.resetUnassignedAnalysis()
            clusters = []
            selectedClusterIDs.removeAll()
            selectedHeadIDs.removeAll()
            progress = AnalysisProgress()
            lastAnalysisSeconds = nil
            await reloadPersistedData()
            return removedHeadCount
        } catch {
            errorMessage = error.localizedDescription
            return 0
        }
    }

    func splitSelectedHeads(from clusterID: Int) async {
        guard !selectedHeadIDs.isEmpty,
              let sourceIndex = clusters.firstIndex(where: { $0.id == clusterID }) else { return }
        let moving = clusters[sourceIndex].headIDs.filter { selectedHeadIDs.contains($0) }
        guard !moving.isEmpty, moving.count < clusters[sourceIndex].headIDs.count else { return }
        let remainingIDs = clusters[sourceIndex].headIDs.filter { !selectedHeadIDs.contains($0) }
        let remainingHeads = heads.filter { remainingIDs.contains($0.id) }
        let newHeads = heads.filter { selectedHeadIDs.contains($0.id) }
        do {
            let remainingDistances = try await inference.pairwiseDistances(for: remainingHeads.map(\.embedding))
            let remainingMedoid = VectorMath.medoidIndex(in: Array(remainingHeads.indices), distances: remainingDistances)
            let newDistances = try await inference.pairwiseDistances(for: newHeads.map(\.embedding))
            let newMedoid = VectorMath.medoidIndex(in: Array(newHeads.indices), distances: newDistances)
            clusters[sourceIndex].headIDs = remainingIDs
            clusters[sourceIndex].mergedEmbedding = VectorMath.mergeCCIP(remainingHeads.map(\.embedding))
            clusters[sourceIndex].representativeHeadID = remainingHeads[remainingMedoid].id
            clusters.append(ClusterResult(
                id: (clusters.map(\.id).max() ?? 0) + 1,
                label: "", headIDs: moving, representativeHeadID: newHeads[newMedoid].id,
                mergedEmbedding: VectorMath.mergeCCIP(newHeads.map(\.embedding))
            ))
            selectedHeadIDs.removeAll()
        } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult
    func publishClusters() async -> Int {
        guard !isReviewBusy else { return 0 }
        let publishable = clusters.compactMap { cluster -> (cluster: ClusterResult, label: String)? in
            let label = cluster.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return label.isEmpty ? nil : (cluster, label)
        }
        guard !publishable.isEmpty else {
            errorMessage = "앨범으로 만들 캐릭터 이름을 입력하세요."
            return 0
        }
        let labels = publishable.map(\.label)
        guard Set(labels).count == labels.count else {
            errorMessage = "중복된 이름의 클러스터를 먼저 병합하세요."
            return 0
        }
        isPublishing = true
        publishingStatus = "앨범 생성 준비 중"
        errorMessage = nil
        defer {
            isPublishing = false
            publishingStatus = ""
        }
        do {
            let headMap = Dictionary(uniqueKeysWithValues: heads.map { ($0.id, $0) })
            var records: [CharacterRecord] = []
            for item in publishable {
                let cluster = item.cluster
                guard let representative = headMap[cluster.representativeHeadID] else {
                    throw AnalysisError.invalidModelOutput("대표 캐릭터 식별자")
                }
                guard cluster.mergedEmbedding.count == AppConstants.embeddingDimensions else {
                    throw AnalysisError.invalidEmbeddingDimension(cluster.mergedEmbedding.count)
                }
                records.append(CharacterRecord(
                    id: 0, label: item.label,
                    representativeAssetIdentifier: representative.assetIdentifier,
                    representativeHeadID: representative.id,
                    mergedEmbedding: cluster.mergedEmbedding,
                    memberHeadIDs: cluster.headIDs
                ))
            }

            logger.info("앨범 생성을 시작합니다. characterCount=\(records.count)")
            for index in records.indices {
                publishingStatus = "Photos 앨범 \(index + 1)/\(records.count) 생성 중"
                let albumID = try await photos.createOrFetchAlbum(label: records[index].label, knownIdentifier: records[index].albumIdentifier)
                let assetIDs = Set(records[index].memberHeadIDs.compactMap { headMap[$0]?.assetIdentifier })
                try await photos.addAssets(assetIDs, toAlbum: albumID)
                records[index].albumIdentifier = albumID
            }

            publishingStatus = "캐릭터 분류 저장 중"
            records = try await repository.saveCharacters(records)
            var assignments: [UUID: UInt64?] = [:]
            for record in records {
                for headID in record.memberHeadIDs { assignments[headID] = record.id }
            }
            try await repository.replaceCharacterAssignments(assignments)
            let publishedCount = records.count
            let publishedClusterIDs = Set(publishable.map(\.cluster.id))
            clusters.removeAll { publishedClusterIDs.contains($0.id) }
            selectedClusterIDs.subtract(publishedClusterIDs)
            selectedHeadIDs.removeAll()
            await reloadPersistedData()
            logger.info("앨범 생성을 완료했습니다. characterCount=\(publishedCount)")
            return publishedCount
        } catch {
            logger.error("앨범 생성에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "앨범 생성 실패: \(error.localizedDescription)"
            return 0
        }
    }

    func syncNewAssets() async {
        guard access == .full else { return }
        guard !characters.isEmpty else { return }
        guard !isReviewBusy else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await reconcileDeletedAssets()
            let creationCutoff = latestRun?.startedAt
                ?? photoRecords.compactMap(\.modificationDate).max()
                ?? Date()
            let removedStaleHeadCount = try await removeStaleUnassignedHeads(
                createdAfter: creationCutoff
            )
            let assets = try await photos.newestAssets(
                limit: AppConstants.maximumInitialAssets,
                createdAfter: creationCutoff
            )
            let pending = try await pendingAssets(from: assets)
            syncLogger.info("새 사진 동기화를 시작합니다. pendingCount=\(pending.count)")
            guard !pending.isEmpty else {
                syncLogger.info("새 사진이 없습니다. staleHeadsRemoved=\(removedStaleHeadCount)")
                return
            }

            syncProgress = AnalysisProgress(total: pending.count)
            currentSyncHeads = []
            currentSyncClassifications = []
            syncResults = []
            var matchedHeadCount = 0
            var unresolvedHeadCount = 0
            var noHeadAssetCount = 0
            try await inference.prepareBenchmarkModels()
            try await analyzeAssetWindows(pending) { window in
                for result in window.assets {
                    let outcome = await processIncrementalAnalyzedAsset(result)
                    matchedHeadCount += outcome.matchedHeadCount
                    unresolvedHeadCount += outcome.unresolvedHeadCount
                    if outcome.state == .processed && outcome.detectedHeadCount == 0 {
                        noHeadAssetCount += 1
                    }
                    switch outcome.state {
                    case .processed:
                        syncResults.append(
                            LiveAssetClassificationResult(
                                assetIdentifier: result.asset.id,
                                heads: currentSyncHeads,
                                classifications: currentSyncClassifications
                            )
                        )
                        syncProgress.processed += 1
                    case .skippedCloudOnly: syncProgress.skipped += 1
                    case .failed: syncProgress.failed += 1
                    case .pending, .processing: break
                    }
                    await Task.yield()
                }
            }
            await reloadPersistedData()
            syncLogger.info("새 사진 동기화를 완료했습니다. assets=\(pending.count), matchedHeads=\(matchedHeadCount), unresolvedHeads=\(unresolvedHeadCount), noHeadAssets=\(noHeadAssetCount), skipped=\(self.syncProgress.skipped), failures=\(self.syncProgress.failed), staleHeadsRemoved=\(removedStaleHeadCount)")
        } catch {
            syncLogger.error("새 사진 동기화에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "새 사진 동기화 실패: \(error.localizedDescription)"
        }
    }

    func reassignHead(_ headID: UUID, to characterID: UInt64?) async {
        do {
            guard let head = heads.first(where: { $0.id == headID }) else { return }
            let previousID = head.characterID
            try await repository.replaceCharacterAssignments([headID: characterID])
            if let characterID,
               let target = characters.first(where: { $0.id == characterID }),
               let albumID = target.albumIdentifier {
                try await photos.addAssets([head.assetIdentifier], toAlbum: albumID)
            }
            if let previousID, previousID != characterID,
               let previous = characters.first(where: { $0.id == previousID }),
               let albumID = previous.albumIdentifier {
                let updatedHeads = try await repository.allHeads()
                let stillBelongs = updatedHeads.contains {
                    $0.assetIdentifier == head.assetIdentifier && $0.characterID == previousID
                }
                if !stillBelongs { try await photos.removeAssets([head.assetIdentifier], fromAlbum: albumID) }
                try await refreshCharacter(previousID)
            }
            if let characterID { try await refreshCharacter(characterID) }
            await reloadPersistedData()
        } catch { errorMessage = error.localizedDescription }
    }

    func assignUnresolved(_ headID: UUID, to characterID: UInt64) async {
        await reassignHead(headID, to: characterID)
    }

    func registerUnresolved(_ headID: UUID, label: String) async {
        guard let head = heads.first(where: { $0.id == headID }), !label.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            var character = CharacterRecord(
                id: 0, label: label.trimmingCharacters(in: .whitespacesAndNewlines),
                representativeAssetIdentifier: head.assetIdentifier, representativeHeadID: head.id,
                mergedEmbedding: head.embedding, memberHeadIDs: [head.id]
            )
            character = try await repository.saveCharacters([character])[0]
            let album = try await photos.createOrFetchAlbum(label: character.label, knownIdentifier: nil)
            try await photos.addAssets([head.assetIdentifier], toAlbum: album)
            character.albumIdentifier = album
            _ = try await repository.saveCharacters([character])
            try await repository.replaceCharacterAssignments([headID: character.id])
            await reloadPersistedData()
        } catch { errorMessage = error.localizedDescription }
    }

    private func processInitialAsset(_ asset: PhotoAssetRecord) async {
        progress.currentAssetIdentifier = asset.id
        currentAnalysisHeads = []
        do {
            let image = try await photos.image(for: asset.id)
            let detected = try await inference.detectHeads(in: image)
            let previewHeads = detected.map { head in
                HeadDetection(
                    id: head.id,
                    assetIdentifier: asset.id,
                    box: head.box,
                    confidence: head.confidence,
                    embedding: [],
                    characterID: nil
                )
            }
            currentAnalysisHeads = previewHeads
            var completed: [HeadDetection] = []
            for (index, var head) in previewHeads.enumerated() {
                head.embedding = try await inference.embedding(for: image, detection: head)
                completed.append(head)
                currentAnalysisHeads[index] = head
            }
            _ = try await repository.replaceHeads(for: asset.id, with: completed)
            try await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .processed))
            progress.processed += 1
        } catch AnalysisError.imageUnavailable {
            try? await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .skippedCloudOnly, errorMessage: "iCloud-only 또는 원본 접근 불가"))
            progress.skipped += 1
        } catch {
            try? await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .failed, errorMessage: error.localizedDescription))
            progress.failed += 1
        }
    }

    private func processIncrementalAnalyzedAsset(
        _ result: AnalyzedAsset
    ) async -> IncrementalAssetOutcome {
        let asset = result.asset
        syncProgress.currentAssetIdentifier = asset.id
        currentSyncHeads = result.heads
        currentSyncClassifications = []

        if let failure = result.failure {
            let state: ProcessingState = failure.isImageUnavailable
                ? .skippedCloudOnly
                : .failed
            try? await repository.savePhoto(PhotoAssetRecord(
                id: asset.id,
                modificationDate: asset.modificationDate,
                state: state,
                errorMessage: failure.message
            ))
            return IncrementalAssetOutcome(state: state)
        }

        do {
            var completed: [HeadDetection] = []
            completed.reserveCapacity(result.heads.count)
            for (index, var head) in result.heads.enumerated() {
                let approximate = try await repository.nearestCharacters(
                    to: head.embedding,
                    count: AppConstants.nearestCandidateCount
                )
                let exact = approximate.isEmpty
                    ? []
                    : try await inference.distances(
                        query: head.embedding,
                        candidates: approximate.map { $0.0.mergedEmbedding }
                    )
                let best = exact.indices.min(by: { exact[$0] < exact[$1] })
                let nearestCharacter = best.map { approximate[$0].0 }
                let nearestDistance = best.map { exact[$0] }
                let isMatched = nearestDistance.map {
                    $0 <= AppConstants.ccipThreshold
                } ?? false
                if isMatched, let nearestCharacter {
                    head.characterID = nearestCharacter.id
                }
                currentSyncHeads[index] = head
                currentSyncClassifications.append(LiveHeadClassification(
                    id: head.id,
                    ordinal: index + 1,
                    matchedLabel: isMatched ? nearestCharacter?.label : nil
                ))
                if let characterID = head.characterID,
                   let albumID = approximate.first(where: {
                       $0.0.id == characterID
                   })?.0.albumIdentifier {
                    try await photos.addAssets([asset.id], toAlbum: albumID)
                }
                completed.append(head)
            }

            let oldCharacterIDs = try await repository.replaceHeads(
                for: asset.id,
                with: completed
            )
            try await repository.savePhoto(PhotoAssetRecord(
                id: asset.id,
                modificationDate: asset.modificationDate,
                state: .processed
            ))
            let newCharacterIDs = Set(completed.compactMap(\.characterID))
            for removedID in oldCharacterIDs.subtracting(newCharacterIDs) {
                if let albumID = characters.first(where: {
                    $0.id == removedID
                })?.albumIdentifier {
                    try await photos.removeAssets([asset.id], fromAlbum: albumID)
                }
            }
            for characterID in oldCharacterIDs.union(newCharacterIDs) {
                try await refreshCharacter(characterID)
            }
            return IncrementalAssetOutcome(
                state: .processed,
                matchedHeadCount: completed.compactMap(\.characterID).count,
                unresolvedHeadCount: completed.filter { $0.characterID == nil }.count,
                detectedHeadCount: completed.count
            )
        } catch {
            syncLogger.error("새 사진 분석에 실패했습니다. assetID=\(asset.id, privacy: .private(mask: .hash)), error=\(error.localizedDescription, privacy: .public)")
            try? await repository.savePhoto(PhotoAssetRecord(
                id: asset.id,
                modificationDate: asset.modificationDate,
                state: .failed,
                errorMessage: error.localizedDescription
            ))
            return IncrementalAssetOutcome(state: .failed)
        }
    }

    private func processIncrementalAsset(_ asset: PhotoAssetRecord) async -> IncrementalAssetOutcome {
        syncProgress.currentAssetIdentifier = asset.id
        currentSyncHeads = []
        currentSyncClassifications = []
        do {
            let image = try await photos.image(for: asset.id)
            let detected = try await inference.detectHeads(in: image)
            let previewHeads = detected.map { head in
                HeadDetection(
                    id: head.id,
                    assetIdentifier: asset.id,
                    box: head.box,
                    confidence: head.confidence,
                    embedding: [],
                    characterID: nil
                )
            }
            currentSyncHeads = previewHeads
            var completed: [HeadDetection] = []
            for (index, var head) in previewHeads.enumerated() {
                head.embedding = try await inference.embedding(for: image, detection: head)
                currentSyncHeads[index] = head
                let approximate = try await repository.nearestCharacters(to: head.embedding, count: AppConstants.nearestCandidateCount)
                let exact = approximate.isEmpty
                    ? []
                    : try await inference.distances(
                        query: head.embedding,
                        candidates: approximate.map { $0.0.mergedEmbedding }
                    )
                let best = exact.indices.min(by: { exact[$0] < exact[$1] })
                let nearestCharacter = best.map { approximate[$0].0 }
                let nearestDistance = best.map { exact[$0] }
                let isMatched = nearestDistance.map { $0 <= AppConstants.ccipThreshold } ?? false
                if isMatched, let nearestCharacter {
                    head.characterID = nearestCharacter.id
                }

                let classification = LiveHeadClassification(
                    id: head.id,
                    ordinal: index + 1,
                    matchedLabel: isMatched ? nearestCharacter?.label : nil
                )
                currentSyncClassifications.append(classification)
                await Task.yield()

                if let characterID = head.characterID,
                   let albumID = approximate.first(where: { $0.0.id == characterID })?.0.albumIdentifier {
                    try await photos.addAssets([asset.id], toAlbum: albumID)
                }
                completed.append(head)
            }
            let oldCharacterIDs = try await repository.replaceHeads(for: asset.id, with: completed)
            try await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .processed))
            let newCharacterIDs = Set(completed.compactMap(\.characterID))
            for removedID in oldCharacterIDs.subtracting(newCharacterIDs) {
                if let albumID = characters.first(where: { $0.id == removedID })?.albumIdentifier {
                    try await photos.removeAssets([asset.id], fromAlbum: albumID)
                }
            }
            let affectedCharacterIDs = oldCharacterIDs.union(newCharacterIDs)
            for characterID in affectedCharacterIDs { try await refreshCharacter(characterID) }
            return IncrementalAssetOutcome(
                state: .processed,
                matchedHeadCount: completed.compactMap(\.characterID).count,
                unresolvedHeadCount: completed.filter { $0.characterID == nil }.count,
                detectedHeadCount: completed.count
            )
        } catch AnalysisError.imageUnavailable {
            try? await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .skippedCloudOnly, errorMessage: "iCloud-only 또는 원본 접근 불가"))
            return IncrementalAssetOutcome(state: .skippedCloudOnly)
        } catch {
            syncLogger.error("새 사진 분석에 실패했습니다. assetID=\(asset.id, privacy: .private(mask: .hash)), error=\(error.localizedDescription, privacy: .public)")
            try? await repository.savePhoto(PhotoAssetRecord(id: asset.id, modificationDate: asset.modificationDate, state: .failed, errorMessage: error.localizedDescription))
            return IncrementalAssetOutcome(state: .failed)
        }
    }

    private func refreshCharacter(_ characterID: UInt64) async throws {
        let allCharacters = try await repository.allCharacters()
        guard var character = allCharacters.first(where: { $0.id == characterID }) else { return }
        let allHeads = try await repository.allHeads()
        let members = allHeads.filter { $0.characterID == characterID }
        guard !members.isEmpty else {
            try await repository.deleteCharacter(characterID)
            return
        }
        character.mergedEmbedding = VectorMath.mergeCCIP(members.map(\.embedding))
        let distances = try await inference.pairwiseDistances(for: members.map(\.embedding))
        let medoid = VectorMath.medoidIndex(in: Array(members.indices), distances: distances)
        character.representativeHeadID = members[medoid].id
        character.representativeAssetIdentifier = members[medoid].assetIdentifier
        character.memberHeadIDs = members.map(\.id)
        _ = try await repository.saveCharacters([character])
    }

    private func reloadPersistedData() async {
        do {
            characters = try await repository.allCharacters()
            heads = try await repository.allHeads()
            photoRecords = try await repository.allPhotos()
            latestRun = try await repository.latestAnalysisRun()
        } catch { errorMessage = error.localizedDescription }
    }

    private func checkpointAnalysisRun() async {
        guard var run = latestRun else { return }
        run.progress = progress
        do { latestRun = try await repository.saveAnalysisRun(run) }
        catch { errorMessage = error.localizedDescription }
    }

    private func pendingAssets(from assets: [PhotoAssetRecord]) async throws -> [PhotoAssetRecord] {
        var pending: [PhotoAssetRecord] = []
        for asset in assets {
            if try await repository.needsProcessing(asset) { pending.append(asset) }
        }
        return pending
    }

    private func removeStaleUnassignedHeads(createdAfter cutoff: Date) async throws -> Int {
        let candidates = heads.filter { $0.characterID == nil }
        let candidateAssetIdentifiers = Set(candidates.map(\.assetIdentifier))
        guard !candidateAssetIdentifiers.isEmpty else { return 0 }
        let recentAssetIdentifiers = await photos.assetIdentifiers(
            candidateAssetIdentifiers,
            createdAfter: cutoff
        )
        let staleHeadIDs = Set(
            candidates.lazy
                .filter { !recentAssetIdentifiers.contains($0.assetIdentifier) }
                .map(\.id)
        )
        guard !staleHeadIDs.isEmpty else { return 0 }
        try await repository.deleteUnassignedHeads(staleHeadIDs)
        heads.removeAll { staleHeadIDs.contains($0.id) }
        return staleHeadIDs.count
    }

    private func reconcileDeletedAssets() async throws {
        let allPhotos = try await repository.allPhotos()
        let tracked = Set(allPhotos.map(\.id))
        guard !tracked.isEmpty else { return }
        let existing = await photos.existingAssetIdentifiers(tracked)
        let removed = tracked.subtracting(existing)
        guard !removed.isEmpty else { return }
        let affected = try await repository.removeAssets(removed)
        for characterID in affected { try await refreshCharacter(characterID) }
    }
}

private struct AssetAnalysisFailure {
    let isImageUnavailable: Bool
    let message: String

    init(_ error: Error) {
        if let analysisError = error as? AnalysisError,
           case .imageUnavailable = analysisError {
            isImageUnavailable = true
        } else {
            isImageUnavailable = false
        }
        message = isImageUnavailable
            ? "iCloud-only 또는 원본 접근 불가"
            : error.localizedDescription
    }
}

private struct DetectedAsset: @unchecked Sendable {
    let asset: PhotoAssetRecord
    let image: UIImage
    let heads: [HeadDetection]
}

private struct DetectedAssetWindow: @unchecked Sendable {
    let requestedAssets: [PhotoAssetRecord]
    let detected: [DetectedAsset]
    let failures: [String: AssetAnalysisFailure]
    let detectionMeasurements: [BenchmarkMeasurement]
    let imageLoadingSeconds: TimeInterval
    let imageLoadingCount: Int
}

private struct AnalyzedAsset {
    let asset: PhotoAssetRecord
    let heads: [HeadDetection]
    let failure: AssetAnalysisFailure?
}

private struct AnalyzedAssetWindow {
    let assets: [AnalyzedAsset]
    let detectionMeasurements: [BenchmarkMeasurement]
    let embeddingMeasurements: [BenchmarkMeasurement]
    let imageLoadingSeconds: TimeInterval
    let imageLoadingCount: Int
}

private struct PendingAssetEmbeddingState {
    let asset: PhotoAssetRecord
    var heads: [HeadDetection]
    var remainingEmbeddingCount: Int
}

private struct PendingEmbeddingWork: @unchecked Sendable {
    let assetIdentifier: String
    let headIndex: Int
    let image: UIImage
    let detection: HeadDetection
}

private struct PendingEmbeddingOutcome {
    let work: [PendingEmbeddingWork]
    let embeddings: [[Float]]
    let measurements: [BenchmarkMeasurement]
    let failure: AssetAnalysisFailure?
}

private actor BoundedAsyncQueue<Element: Sendable> {
    private let capacity: Int
    private var buffer: [Element] = []
    private var waitingConsumers: [CheckedContinuation<Element?, Never>] = []
    private var waitingProducers: [(
        element: Element,
        continuation: CheckedContinuation<Void, Never>
    )] = []
    private var isFinished = false

    init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
    }

    func send(_ element: Element) async {
        guard !isFinished else { return }
        if !waitingConsumers.isEmpty {
            waitingConsumers.removeFirst().resume(returning: element)
            return
        }
        if buffer.count < capacity {
            buffer.append(element)
            return
        }
        await withCheckedContinuation { continuation in
            waitingProducers.append((element, continuation))
        }
    }

    func next() async -> Element? {
        if !buffer.isEmpty {
            let element = buffer.removeFirst()
            admitWaitingProducer()
            return element
        }
        if !waitingProducers.isEmpty {
            let producer = waitingProducers.removeFirst()
            producer.continuation.resume()
            return producer.element
        }
        if isFinished { return nil }
        return await withCheckedContinuation { continuation in
            waitingConsumers.append(continuation)
        }
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        let consumers = waitingConsumers
        waitingConsumers.removeAll()
        consumers.forEach { $0.resume(returning: nil) }
        let producers = waitingProducers
        waitingProducers.removeAll()
        producers.forEach { $0.continuation.resume() }
    }

    private func admitWaitingProducer() {
        guard !waitingProducers.isEmpty, !isFinished else { return }
        let producer = waitingProducers.removeFirst()
        if !waitingConsumers.isEmpty {
            waitingConsumers.removeFirst().resume(returning: producer.element)
        } else {
            buffer.append(producer.element)
        }
        producer.continuation.resume()
    }
}

private struct IncrementalAssetOutcome {
    let state: ProcessingState
    var matchedHeadCount = 0
    var unresolvedHeadCount = 0
    var detectedHeadCount = 0
}

struct LiveHeadClassification: Identifiable, Sendable {
    let id: UUID
    let ordinal: Int
    let matchedLabel: String?

    var isMatched: Bool { matchedLabel != nil }
}

struct LiveAssetClassificationResult: Identifiable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
}
