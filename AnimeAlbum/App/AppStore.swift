import Foundation
import OSLog
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var access: PhotoLibraryAccess = .notDetermined
    @Published private(set) var isSyncing = false
    @Published private(set) var isAnalyzingAssets = false
    @Published private(set) var syncProgress = AnalysisProgress()
    @Published private(set) var currentSyncHeads: [HeadDetection] = []
    @Published private(set) var currentSyncClassifications: [LiveHeadClassification] = []
    @Published private(set) var syncResults: [LiveAssetClassificationResult] = []
    @Published private(set) var heads: [HeadDetection] = []
    @Published private(set) var unresolvedClusters: [ClusterResult] = []
    @Published private(set) var characters: [CharacterRecord] = []
    @Published private(set) var photoRecords: [PhotoAssetRecord] = []
    @Published private(set) var isClusteringUnresolved = false
    @Published private(set) var isUpdatingUnresolved = false
    @Published var errorMessage: String?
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
        heads.filter { $0.characterID == nil }
    }

    var isBusy: Bool {
        isSyncing
            || isClusteringUnresolved
            || isUpdatingUnresolved
            || isBenchmarking
            || isLoadingComputePlan
    }

    var hasAnalysisReview: Bool {
        syncProgress.total > 0 || !syncResults.isEmpty
    }

    func start() async {
        access = await photos.authorizationStatus()
        runtimeReport = await inference.runtimeReport()
        await reloadPersistedData()
        await refreshUnresolvedClusters()
        await photos.startObservingChanges { [weak self] in
            Task { @MainActor in await self?.syncNewAssets() }
        }
        if access == .full { await syncNewAssets() }
    }

    func requestAccess() async {
        access = await photos.requestFullAccess()
        if access == .full { await syncNewAssets() }
    }

    func loadComputePlanReports() async {
        guard !isBusy else { return }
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
        guard access == .full, !assetIdentifiers.isEmpty, !isBusy else {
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
                label: "사진에서 캐릭터를 찾는 중",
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
                    throw AnalysisError.invalidModelOutput("캐릭터 찾기 결과 이미지 수")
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
                throw AnalysisError.invalidModelOutput("특징 비교 결과 수")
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

    func syncNewAssets() async {
        guard access == .full else { return }
        guard !isBusy else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await reconcileDeletedAssets()
            let creationCutoff = latestRun?.startedAt
                ?? photoRecords.compactMap(\.modificationDate).max()
                ?? Date()
            let assets = try await photos.newestAssets(
                limit: AppConstants.maximumInitialAssets,
                createdAfter: creationCutoff
            )
            try await processIncrementalAssets(assets)
        } catch {
            syncLogger.error("새 사진 동기화에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "새 사진 동기화 실패: \(error.localizedDescription)"
        }
    }

    func addSelectedAssets(_ assetIdentifiers: [String]) async {
        guard access == .full, !assetIdentifiers.isEmpty else {
            if access != .full {
                errorMessage = AnalysisError.fullPhotoAccessRequired.localizedDescription
            }
            return
        }
        guard !isBusy else { return }

        isSyncing = true
        defer { isSyncing = false }
        do {
            try await reconcileDeletedAssets()
            let assets = try await photos.assets(identifiers: assetIdentifiers)
            try await processIncrementalAssets(assets)
        } catch {
            syncLogger.error("선택한 사진 추가에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "사진 추가 실패: \(error.localizedDescription)"
        }
    }

    private func processIncrementalAssets(_ assets: [PhotoAssetRecord]) async throws {
        let pending = try await pendingAssets(from: assets)
        syncLogger.info("새 사진 동기화를 시작합니다. pendingCount=\(pending.count)")
        guard !pending.isEmpty else {
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            syncLogger.info("새 사진이 없습니다.")
            return
        }

        isAnalyzingAssets = true
        syncProgress = AnalysisProgress(total: pending.count)
        currentSyncHeads = []
        currentSyncClassifications = []
        defer {
            isAnalyzingAssets = false
            syncProgress.currentAssetIdentifier = nil
            currentSyncHeads = []
            currentSyncClassifications = []
        }

        var matchedHeadCount = 0
        var unresolvedHeadCount = 0
        var noHeadAssetCount = 0
        var reviewResults: [LiveAssetClassificationResult] = []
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
                    reviewResults.append(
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
        await refreshUnresolvedClusters()
        if !reviewResults.isEmpty {
            syncResults = reviewResults
        }
        syncLogger.info("새 사진 동기화를 완료했습니다. assets=\(pending.count), matchedHeads=\(matchedHeadCount), unresolvedHeads=\(unresolvedHeadCount), noHeadAssets=\(noHeadAssetCount), skipped=\(self.syncProgress.skipped), failures=\(self.syncProgress.failed)")
    }

    func reassignHead(_ headID: UUID, to characterID: UInt64?) async {
        _ = await reassignHeads([headID], to: characterID)
    }

    func reassignHeads(
        _ headIDs: Set<UUID>,
        to characterID: UInt64?
    ) async -> Bool {
        guard !isBusy, !headIDs.isEmpty else { return false }
        if let characterID,
           !characters.contains(where: { $0.id == characterID }) {
            return false
        }
        let selectedHeads = heads.filter { headIDs.contains($0.id) }
        guard !selectedHeads.isEmpty else { return false }
        if selectedHeads.allSatisfy({ $0.characterID == characterID }) {
            return true
        }

        isUpdatingUnresolved = true
        errorMessage = nil

        do {
            let previousCharacterIDs = Set(
                selectedHeads.compactMap(\.characterID)
            )
            let assetIdentifiers = Set(
                selectedHeads.map(\.assetIdentifier)
            )

            try await repository.replaceCharacterAssignments(
                Dictionary(
                    uniqueKeysWithValues: selectedHeads.map {
                        ($0.id, characterID)
                    }
                )
            )
            heads = heads.map { head in
                guard headIDs.contains(head.id) else { return head }
                var updated = head
                updated.characterID = characterID
                return updated
            }
            Task { [weak self] in
                await self?.finishReassignment(
                    assetIdentifiers: assetIdentifiers,
                    previousCharacterIDs: previousCharacterIDs,
                    characterID: characterID
                )
            }
            return true
        } catch {
            isUpdatingUnresolved = false
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func finishReassignment(
        assetIdentifiers: Set<String>,
        previousCharacterIDs: Set<UInt64>,
        characterID: UInt64?
    ) async {
        defer { isUpdatingUnresolved = false }
        do {
            if let characterID,
               var target = characters.first(where: { $0.id == characterID }) {
                let albumID = try await photos.createOrFetchAlbum(
                    label: target.label,
                    knownIdentifier: target.albumIdentifier
                )
                try await photos.addAssets(assetIdentifiers, toAlbum: albumID)
                if target.albumIdentifier != albumID {
                    target.albumIdentifier = albumID
                    _ = try await repository.saveCharacters([target])
                }
            }

            let updatedHeads = try await repository.allHeads()
            for previousID in previousCharacterIDs where previousID != characterID {
                if let previous = characters.first(where: {
                    $0.id == previousID
                }), let albumID = previous.albumIdentifier {
                    let removableAssets = Set(
                        assetIdentifiers.filter { assetIdentifier in
                            !updatedHeads.contains {
                                $0.assetIdentifier == assetIdentifier
                                    && $0.characterID == previousID
                            }
                        }
                    )
                    if !removableAssets.isEmpty {
                        try await photos.removeAssets(
                            removableAssets,
                            fromAlbum: albumID
                        )
                    }
                }
                try await refreshCharacter(previousID)
            }

            if let characterID {
                try await refreshCharacter(characterID)
            }
            await reloadPersistedData()
            await refreshUnresolvedClusters()
        } catch {
            errorMessage = error.localizedDescription
            await reloadPersistedData()
            await refreshUnresolvedClusters()
        }
    }

    func assignUnresolvedCluster(
        _ clusterID: Int,
        headIDs selectedHeadIDs: Set<UUID>,
        to characterID: UInt64
    ) async -> Bool {
        guard !isBusy,
              let cluster = unresolvedClusters.first(where: { $0.id == clusterID }),
              var character = characters.first(where: { $0.id == characterID }) else { return false }
        let headIDs = Set(cluster.headIDs).intersection(selectedHeadIDs)
        let members = heads.filter {
            headIDs.contains($0.id) && $0.characterID == nil
        }
        guard !members.isEmpty else { return false }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer { isUpdatingUnresolved = false }
        do {
            let albumID = try await photos.createOrFetchAlbum(
                label: character.label,
                knownIdentifier: character.albumIdentifier
            )
            try await photos.addAssets(
                Set(members.map(\.assetIdentifier)),
                toAlbum: albumID
            )
            if character.albumIdentifier != albumID {
                character.albumIdentifier = albumID
                _ = try await repository.saveCharacters([character])
            }
            let assignments = Dictionary(
                uniqueKeysWithValues: members.map {
                    ($0.id, Optional(characterID))
                }
            )
            try await repository.replaceCharacterAssignments(assignments)
            try await refreshCharacter(characterID)
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func mergeUnresolvedClusters(_ clusterIDs: Set<Int>) async -> Bool {
        guard !isBusy, clusterIDs.count > 1 else { return false }
        let selectedClusters = unresolvedClusters.filter {
            clusterIDs.contains($0.id)
        }
        guard selectedClusters.count > 1 else { return false }

        let unresolvedHeadIDs = Set(unresolvedHeads.map(\.id))
        let headIDs = Set(selectedClusters.flatMap(\.headIDs))
            .intersection(unresolvedHeadIDs)
        guard !headIDs.isEmpty else { return false }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer { isUpdatingUnresolved = false }
        do {
            let groupID = UUID()
            try await repository.replaceUnresolvedGroupAssignments(
                Dictionary(
                    uniqueKeysWithValues: headIDs.map {
                        ($0, Optional(groupID))
                    }
                )
            )
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteUnresolvedClusters(_ clusterIDs: Set<Int>) async -> Bool {
        guard !isBusy, !clusterIDs.isEmpty else { return false }
        let headIDs = Set(
            unresolvedClusters
                .filter { clusterIDs.contains($0.id) }
                .flatMap(\.headIDs)
        )
        return await deleteUnresolvedHeads(headIDs)
    }

    func deleteUnresolvedHeads(_ selectedHeadIDs: Set<UUID>) async -> Bool {
        guard !isBusy, !selectedHeadIDs.isEmpty else { return false }
        let unresolvedHeadIDs = Set(unresolvedHeads.map(\.id))
        let headIDs = selectedHeadIDs.intersection(unresolvedHeadIDs)
        guard !headIDs.isEmpty else { return false }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer { isUpdatingUnresolved = false }
        do {
            try await repository.deleteUnassignedHeads(headIDs)
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func splitUnresolvedCluster(
        _ clusterID: Int,
        headIDs selectedHeadIDs: Set<UUID>
    ) async -> Bool {
        guard !isBusy,
              let clusterIndex = unresolvedClusters.firstIndex(where: {
                  $0.id == clusterID
              }) else { return false }

        let cluster = unresolvedClusters[clusterIndex]
        let clusterHeadIDs = Set(cluster.headIDs)
        let separatedHeadIDs = clusterHeadIDs.intersection(selectedHeadIDs)
        let remainingHeadIDs = clusterHeadIDs.subtracting(separatedHeadIDs)
        guard !separatedHeadIDs.isEmpty, !remainingHeadIDs.isEmpty else {
            return false
        }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer { isUpdatingUnresolved = false }
        do {
            let separatedGroupID = UUID()
            let remainingGroupID = UUID()
            let assignments = Dictionary(
                uniqueKeysWithValues:
                    separatedHeadIDs.map {
                        ($0, Optional(separatedGroupID))
                    }
                    + remainingHeadIDs.map {
                        ($0, Optional(remainingGroupID))
                    }
            )
            try await repository.replaceUnresolvedGroupAssignments(assignments)
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func registerUnresolvedCluster(
        _ clusterID: Int,
        headIDs selectedHeadIDs: Set<UUID>,
        label: String
    ) async -> Bool {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !label.isEmpty,
              !characters.contains(where: {
                  $0.label.compare(label, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
              }),
              let cluster = unresolvedClusters.first(where: { $0.id == clusterID }) else {
            if !label.isEmpty,
               characters.contains(where: {
                   $0.label.compare(label, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
               }) {
                errorMessage = "이미 등록된 이름입니다."
            }
            return false
        }
        let headIDs = Set(cluster.headIDs).intersection(selectedHeadIDs)
        let members = heads.filter {
            headIDs.contains($0.id)
                && $0.characterID == nil
                && $0.embedding.count == AppConstants.embeddingDimensions
        }
        guard !members.isEmpty else { return false }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer { isUpdatingUnresolved = false }
        do {
            let distances = try await inference.pairwiseDistances(
                for: members.map(\.embedding)
            )
            let medoid = VectorMath.medoidIndex(
                in: Array(members.indices),
                distances: distances
            )
            let representative = members[medoid]
            let albumID = try await photos.createOrFetchAlbum(
                label: label,
                knownIdentifier: nil
            )
            try await photos.addAssets(
                Set(members.map(\.assetIdentifier)),
                toAlbum: albumID
            )
            var character = CharacterRecord(
                id: 0,
                label: label,
                representativeAssetIdentifier: representative.assetIdentifier,
                representativeHeadID: representative.id,
                mergedEmbedding: VectorMath.mergeCCIP(
                    members.map(\.embedding)
                ),
                albumIdentifier: albumID,
                memberHeadIDs: members.map(\.id)
            )
            character = try await repository.saveCharacters([character])[0]
            let assignments = Dictionary(
                uniqueKeysWithValues: members.map {
                    ($0.id, Optional(character.id))
                }
            )
            try await repository.replaceCharacterAssignments(assignments)
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func makeUnresolvedCluster(
        id: Int,
        members: [HeadDetection]
    ) async throws -> ClusterResult {
        let representative: HeadDetection
        if members.count == 1 {
            representative = members[0]
        } else {
            let distances = try await inference.pairwiseDistances(
                for: members.map(\.embedding)
            )
            let medoid = VectorMath.medoidIndex(
                in: Array(members.indices),
                distances: distances
            )
            representative = members[medoid]
        }
        return ClusterResult(
            id: id,
            label: "",
            headIDs: members.map(\.id),
            representativeHeadID: representative.id,
            mergedEmbedding: VectorMath.mergeCCIP(members.map(\.embedding))
        )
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

    private func refreshUnresolvedClusters() async {
        let candidates = UnresolvedClustering.candidates(in: heads)
        guard !candidates.isEmpty else {
            unresolvedClusters = []
            return
        }

        isClusteringUnresolved = true
        defer { isClusteringUnresolved = false }
        do {
            let automaticCandidates = candidates.filter {
                $0.unresolvedGroupID == nil
            }
            var clusters: [ClusterResult] = []
            if !automaticCandidates.isEmpty {
                let distances = try await inference.pairwiseDistances(
                    for: automaticCandidates.map(\.embedding)
                )
                clusters = try clustering.cluster(
                    heads: automaticCandidates,
                    distances: distances
                )
            }

            let manualGroups = Dictionary(
                grouping: candidates.compactMap { head in
                    head.unresolvedGroupID.map { ($0, head) }
                },
                by: { $0.0 }
            )
            var nextClusterID = (clusters.map(\.id).max() ?? -1) + 1
            for groupID in manualGroups.keys.sorted(by: {
                $0.uuidString < $1.uuidString
            }) {
                guard let entries = manualGroups[groupID] else { continue }
                clusters.append(
                    try await makeUnresolvedCluster(
                        id: nextClusterID,
                        members: entries.map { $0.1 }
                    )
                )
                nextClusterID += 1
            }
            guard !Task.isCancelled else { return }
            unresolvedClusters = clusters
        } catch {
            unresolvedClusters = []
            errorMessage = "미등록 캐릭터 클러스터링 실패: \(error.localizedDescription)"
        }
    }

    private func pendingAssets(from assets: [PhotoAssetRecord]) async throws -> [PhotoAssetRecord] {
        var pending: [PhotoAssetRecord] = []
        for asset in assets {
            if try await repository.needsProcessing(asset) { pending.append(asset) }
        }
        return pending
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
