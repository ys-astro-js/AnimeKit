import Foundation
import Observation
import OSLog
import UIKit

@MainActor
@Observable
final class AppStore {
    private(set) var access: PhotoLibraryAccess = .notDetermined
    private(set) var isSyncing = false
    private(set) var isAnalyzingAssets = false
    private(set) var syncProgress = AnalysisProgress()
    private(set) var currentSyncHeads: [HeadDetection] = []
    private(set) var currentSyncClassifications: [LiveHeadClassification] = []
    private(set) var syncResults: [LiveAssetClassificationResult] = []
    private(set) var heads: [HeadDetection] = []
    private(set) var unresolvedHeads: [HeadDetection] = []
    private(set) var headsByID: [UUID: HeadDetection] = [:]
    private(set) var headsByCharacterID: [UInt64: [HeadDetection]] = [:]
    private(set) var characterImageCounts: [UInt64: Int] = [:]
    private(set) var characterLabelsByID: [UInt64: String] = [:]
    private(set) var unresolvedClusters: [ClusterResult] = []
    private(set) var characters: [CharacterRecord] = []
    private(set) var photoRecords: [PhotoAssetRecord] = []
    private(set) var isClusteringUnresolved = false
    private(set) var isUpdatingUnresolved = false
    var errorMessage: String?

    private let inference: any InferenceEngine
    private let clustering: any ClusteringService
    private let repository: any CharacterRepository
    let photos: any PhotoLibraryService
    private let syncLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeAlbum",
        category: "PhotoSync"
    )
    private var hasStarted = false
    private var syncRequestedWhileBusy = false
    private var headsByAssetIdentifier: [String: [HeadDetection]] = [:]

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

    var isBusy: Bool {
        isSyncing
            || isClusteringUnresolved
            || isUpdatingUnresolved
    }

    var hasAnalysisReview: Bool {
        syncProgress.total > 0 || !syncResults.isEmpty
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        access = await photos.authorizationStatus()
        await reloadPersistedData()
        await establishSyncBaselineIfNeeded()
        await refreshUnresolvedClusters()
        await photos.startObservingChanges { [weak self] in
            Task { @MainActor in await self?.syncNewAssets() }
        }
        if access == .full { await syncNewAssets() }
    }

    func requestAccess() async {
        access = await photos.requestFullAccess()
        if access == .full {
            await establishSyncBaselineIfNeeded()
            await syncNewAssets()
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

        var embeddingQueue = FIFOQueue<PendingEmbeddingWork>()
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
                    assets: immediateResults
                ))

                while let nextWork = embeddingQueue.popFirst() {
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
    }

    private func detectAssetWindow(
        _ assets: [PhotoAssetRecord]
    ) async -> DetectedAssetWindow {
        var loaded: [(asset: PhotoAssetRecord, image: UIImage)] = []
        var failures: [String: AssetAnalysisFailure] = [:]

        for asset in assets {
            do {
                try Task.checkCancellation()
                let image = try await photos.image(for: asset.id)
                loaded.append((asset, image))
            } catch {
                failures[asset.id] = AssetAnalysisFailure(error)
            }
        }

        var detected: [DetectedAsset] = []
        for loadedAsset in loaded {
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

    private func embedPendingWork(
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

    private func applyEmbeddingOutcome(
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

    func syncNewAssets() async {
        guard access == .full else { return }
        guard !isBusy else {
            syncRequestedWhileBusy = true
            return
        }
        isSyncing = true
        repeat {
            syncRequestedWhileBusy = false
            do {
                try await syncNewAssetsOnce()
            } catch {
                syncLogger.error("새 사진 동기화에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
                errorMessage = "새 사진 동기화 실패: \(error.localizedDescription)"
            }
        } while syncRequestedWhileBusy
        isSyncing = false
    }

    private func syncNewAssetsOnce() async throws {
        try await reconcileDeletedAssets()

        let retryIdentifiers = photoRecords.compactMap { photo in
            photo.state == .processed ? nil : photo.id
        }
        if !retryIdentifiers.isEmpty {
            let retryAssets = try await photos.assets(identifiers: retryIdentifiers)
            try await processIncrementalAssets(retryAssets)
        }

        guard var cursor = try await repository.syncCursor() else {
            await establishSyncBaselineIfNeeded()
            return
        }

        while true {
            let assets = try await photos.assetsCreated(
                after: cursor,
                limit: AppConstants.maximumPhotoBatchSize
            )
            guard !assets.isEmpty else { break }
            try await processIncrementalAssets(assets)
            guard let advanced = Self.advancedCursor(cursor, through: assets) else {
                break
            }
            cursor = advanced
            try await repository.saveSyncCursor(cursor)
            if assets.count < AppConstants.maximumPhotoBatchSize { break }
        }
    }

    private func establishSyncBaselineIfNeeded() async {
        do {
            guard try await repository.syncCursor() == nil else { return }
            try await repository.saveSyncCursor(
                PhotoSyncCursor(
                    creationDate: Date(),
                    processedIdentifiersAtDate: []
                )
            )
        } catch {
            errorMessage = "사진 동기화 기준 저장 실패: \(error.localizedDescription)"
        }
    }

    private static func advancedCursor(
        _ cursor: PhotoSyncCursor,
        through assets: [PhotoAssetRecord]
    ) -> PhotoSyncCursor? {
        cursor.advanced(through: assets)
    }

    func addSelectedAssets(_ assetIdentifiers: [String]) async {
        // Manual history import is independent from the automatic new-photo cursor.
        guard access == .full, !assetIdentifiers.isEmpty else {
            if access != .full {
                errorMessage = AnalysisError.fullPhotoAccessRequired.localizedDescription
            }
            return
        }
        guard !isBusy else { return }

        isSyncing = true
        defer {
            isSyncing = false
            scheduleQueuedSyncIfNeeded()
        }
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
        var albumAdditions: [String: Set<String>] = [:]
        var albumRemovals: [String: Set<String>] = [:]
        var affectedCharacterIDs = Set<UInt64>()
        var analysisUpdates: [PhotoAnalysisUpdate] = []
        try await inference.prepareModels()
        try await analyzeAssetWindows(pending) { window in
            for result in window.assets {
                let outcome = await processIncrementalAnalyzedAsset(result)
                matchedHeadCount += outcome.matchedHeadCount
                unresolvedHeadCount += outcome.unresolvedHeadCount
                if outcome.state == .processed && outcome.detectedHeadCount == 0 {
                    noHeadAssetCount += 1
                }
                for (albumID, identifiers) in outcome.albumAdditions {
                    albumAdditions[albumID, default: []].formUnion(identifiers)
                }
                for (albumID, identifiers) in outcome.albumRemovals {
                    albumRemovals[albumID, default: []].formUnion(identifiers)
                }
                affectedCharacterIDs.formUnion(outcome.affectedCharacterIDs)
                if let analysisUpdate = outcome.analysisUpdate {
                    analysisUpdates.append(analysisUpdate)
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
        for (albumID, identifiers) in albumAdditions {
            try await photos.addAssets(identifiers, toAlbum: albumID)
            albumRemovals[albumID]?.subtract(identifiers)
        }
        for (albumID, identifiers) in albumRemovals {
            try await photos.removeAssets(identifiers, fromAlbum: albumID)
        }
        try await repository.replaceAnalyses(analysisUpdates)
        for characterID in affectedCharacterIDs {
            try await refreshCharacter(characterID)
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }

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
            rebuildDerivedIndexes()
            try await finishReassignment(
                assetIdentifiers: assetIdentifiers,
                previousCharacterIDs: previousCharacterIDs,
                characterID: characterID
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return false
        }
    }

    private func finishReassignment(
        assetIdentifiers: Set<String>,
        previousCharacterIDs: Set<UInt64>,
        characterID: UInt64?
    ) async throws {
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

        for previousID in previousCharacterIDs where previousID != characterID {
            if let previous = characters.first(where: {
                $0.id == previousID
            }), let albumID = previous.albumIdentifier {
                let remainingHeads = try await repository.heads(
                    characterID: previousID
                )
                let remainingAssetIDs = Set(remainingHeads.map(\.assetIdentifier))
                let removableAssets = assetIdentifiers.subtracting(remainingAssetIDs)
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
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
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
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
            var albumAdditions: [String: Set<String>] = [:]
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
                    albumAdditions[albumID, default: []].insert(asset.id)
                }
                completed.append(head)
            }

            let oldCharacterIDs = Set(
                headsByAssetIdentifier[asset.id, default: []]
                    .compactMap(\.characterID)
            )
            let analysisUpdate = PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: asset.id,
                    creationDate: asset.creationDate,
                    modificationDate: asset.modificationDate,
                    state: .processed
                ),
                heads: completed
            )
            let newCharacterIDs = Set(completed.compactMap(\.characterID))
            var albumRemovals: [String: Set<String>] = [:]
            for removedID in oldCharacterIDs.subtracting(newCharacterIDs) {
                if let albumID = characters.first(where: {
                    $0.id == removedID
                })?.albumIdentifier {
                    albumRemovals[albumID, default: []].insert(asset.id)
                }
            }
            return IncrementalAssetOutcome(
                state: .processed,
                matchedHeadCount: completed.compactMap(\.characterID).count,
                unresolvedHeadCount: completed.filter { $0.characterID == nil }.count,
                detectedHeadCount: completed.count,
                albumAdditions: albumAdditions,
                albumRemovals: albumRemovals,
                affectedCharacterIDs: oldCharacterIDs.union(newCharacterIDs),
                analysisUpdate: analysisUpdate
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

    private func refreshCharacter(_ characterID: UInt64) async throws {
        guard var character = try await repository.character(id: characterID) else {
            return
        }
        let members = try await repository.heads(characterID: characterID)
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
            let snapshot = try await repository.snapshot()
            characters = snapshot.characters
            heads = snapshot.heads
            photoRecords = snapshot.photos
            rebuildDerivedIndexes()
        } catch { errorMessage = error.localizedDescription }
    }

    private func refreshUnresolvedClusters() async {
        let candidates = UnresolvedClustering.candidates(in: heads)
        guard !candidates.isEmpty else {
            unresolvedClusters = []
            return
        }

        isClusteringUnresolved = true
        defer {
            isClusteringUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
        do {
            let automaticCandidates = candidates.filter {
                $0.unresolvedGroupID == nil
            }
            var clusters: [ClusterResult] = []
            if !automaticCandidates.isEmpty {
                let distances = try await inference.pairwiseDistances(
                    for: automaticCandidates.map(\.embedding)
                )
                clusters = try await clustering.cluster(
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
        try await repository.assetsNeedingProcessing(assets)
    }

    private func reconcileDeletedAssets() async throws {
        let tracked = Set(photoRecords.map(\.id))
        guard !tracked.isEmpty else { return }
        let existing = await photos.existingAssetIdentifiers(tracked)
        let removed = tracked.subtracting(existing)
        guard !removed.isEmpty else { return }
        let affected = try await repository.removeAssets(removed)
        for characterID in affected { try await refreshCharacter(characterID) }
    }

    private func rebuildDerivedIndexes() {
        headsByID = Dictionary(uniqueKeysWithValues: heads.map { ($0.id, $0) })
        unresolvedHeads = heads.filter { $0.characterID == nil }
        headsByCharacterID = Dictionary(
            grouping: heads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: \.0
        ).mapValues { $0.map(\.1) }
        headsByAssetIdentifier = Dictionary(grouping: heads, by: \.assetIdentifier)
        characterImageCounts = headsByCharacterID.mapValues { members in
            Set(members.map(\.assetIdentifier)).count
        }
        characterLabelsByID = Dictionary(
            uniqueKeysWithValues: characters.map { ($0.id, $0.label) }
        )
    }

    private func scheduleQueuedSyncIfNeeded() {
        guard syncRequestedWhileBusy else { return }
        Task { [weak self] in
            await self?.syncNewAssets()
        }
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
}

private struct AnalyzedAsset {
    let asset: PhotoAssetRecord
    let heads: [HeadDetection]
    let failure: AssetAnalysisFailure?
}

private struct AnalyzedAssetWindow {
    let assets: [AnalyzedAsset]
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
    let failure: AssetAnalysisFailure?
}

private struct FIFOQueue<Element> {
    private var storage: [Element] = []
    private var readIndex = 0

    mutating func append(contentsOf elements: [Element]) {
        storage.append(contentsOf: elements)
    }

    mutating func popFirst() -> Element? {
        guard readIndex < storage.count else { return nil }
        let element = storage[readIndex]
        readIndex += 1
        compactIfNeeded()
        return element
    }

    mutating func removeAll(where shouldRemove: (Element) throws -> Bool) rethrows {
        storage = try storage[readIndex...].filter { try !shouldRemove($0) }
        readIndex = 0
    }

    private mutating func compactIfNeeded() {
        guard readIndex > 64, readIndex * 2 >= storage.count else { return }
        storage.removeFirst(readIndex)
        readIndex = 0
    }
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
    var albumAdditions: [String: Set<String>] = [:]
    var albumRemovals: [String: Set<String>] = [:]
    var affectedCharacterIDs: Set<UInt64> = []
    var analysisUpdate: PhotoAnalysisUpdate?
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
