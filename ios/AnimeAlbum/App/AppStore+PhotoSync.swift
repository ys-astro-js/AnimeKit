import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
    func syncNewAssets(
        allowDuringInitialPreparation: Bool = false
    ) async {
        guard isSceneActive else {
            syncRequestedWhileBusy = true
            return
        }
        guard allowDuringInitialPreparation
                || !isPreparingInitialContent else {
            syncRequestedWhileBusy = true
            return
        }
        if let activeSyncTask {
            syncRequestedWhileBusy = true
            await activeSyncTask.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performSyncNewAssets()
            self.activeSyncTask = nil
        }
        activeSyncTask = task
        await task.value
    }

    private func performSyncNewAssets() async {
        guard isSceneActive, !Task.isCancelled else {
            syncRequestedWhileBusy = true
            return
        }
        let latestAccess = await photos.authorizationStatus()
        access = latestAccess
        guard latestAccess == .full else { return }
        guard !isBusy else {
            syncRequestedWhileBusy = true
            return
        }
        isSyncing = true
        syncRequestedWhileBusy = false
        var shouldRefreshDuplicateImages = false
        defer {
            isSyncing = false
            if shouldRefreshDuplicateImages {
                scheduleDuplicateImageRefreshAfterPhotoProcessing()
            }
            scheduleQueuedSyncIfNeeded()
        }

        do {
            guard !Task.isCancelled else { return }
            shouldRefreshDuplicateImages = try await syncNewAssetsOnce()
        } catch is CancellationError {
            syncRequestedWhileBusy = !isSceneActive
        } catch {
            guard isSceneActive, !Task.isCancelled else {
                syncRequestedWhileBusy = true
                return
            }
            syncLogger.error("새 사진 동기화에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "새 사진 동기화 실패: \(error.localizedDescription)"
        }
    }

    func requestPhotoSync() {
        guard isSceneActive else {
            syncRequestedWhileBusy = true
            return
        }
        Task { @MainActor [weak self] in
            await self?.syncNewAssets()
        }
    }

    func syncNewAssetsOnce() async throws -> Bool {
        try ensureForegroundAnalysisAllowed()
        try await reconcileDeletedAssets()
        var didProcessPhotos = false

        let retryIdentifiers = photoRecords.compactMap { photo in
            switch photo.state {
            case .pending, .processing:
                photo.id
            case .processed, .skippedCloudOnly, .failed:
                nil
            }
        }
        if !retryIdentifiers.isEmpty {
            guard !Task.isCancelled else { return didProcessPhotos }
            let retryAssets = try await photos.assets(
                identifiers: retryIdentifiers
            )
            if try await processIncrementalAssets(retryAssets) {
                didProcessPhotos = true
            }
        }

        guard var cursor = try await repository.syncCursor() else {
            await establishSyncBaselineIfNeeded()
            return didProcessPhotos
        }

        while true {
            try ensureForegroundAnalysisAllowed()
            let assets = try await photos.assetsCreated(
                after: cursor
            )
            guard !assets.isEmpty else { break }
            if try await processIncrementalAssets(assets) {
                didProcessPhotos = true
            }
            guard let advanced = Self.advancedCursor(cursor, through: assets) else {
                break
            }
            cursor = advanced
            try await repository.saveSyncCursor(cursor)
        }
        return didProcessPhotos
    }

    func establishSyncBaselineIfNeeded() async {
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
        var shouldRefreshDuplicateImages = false
        defer {
            isSyncing = false
            if shouldRefreshDuplicateImages {
                scheduleDuplicateImageRefreshAfterPhotoProcessing()
            }
            scheduleQueuedSyncIfNeeded()
        }
        do {
            try await reconcileDeletedAssets()
            guard !Task.isCancelled else { return }
            let assets = try await photos.assets(
                identifiers: assetIdentifiers
            )
            shouldRefreshDuplicateImages = try await processIncrementalAssets(
                assets
            )
        } catch {
            syncLogger.error("선택한 사진 추가에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "사진 추가 실패: \(error.localizedDescription)"
        }
    }

    func reanalyzeAsset(_ assetIdentifier: String) async {
        guard access == .full else {
            errorMessage = AnalysisError.fullPhotoAccessRequired
                .localizedDescription
            return
        }
        guard !assetIdentifier.isEmpty, !isBusy else { return }

        isSyncing = true
        errorMessage = nil
        var shouldRefreshDuplicateImages = false
        defer {
            isSyncing = false
            if shouldRefreshDuplicateImages {
                scheduleDuplicateImageRefreshAfterPhotoProcessing()
            }
            scheduleQueuedSyncIfNeeded()
        }

        do {
            try await reconcileDeletedAssets()
            let assets = try await photos.assets(
                identifiers: [assetIdentifier]
            )
            guard !assets.isEmpty else {
                throw AnalysisError.imageUnavailable
            }
            shouldRefreshDuplicateImages = try await processIncrementalAssets(
                assets,
                forceReanalysis: true
            )
        } catch {
            syncLogger.error("사진 다시 분석에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "사진 다시 분석 실패: \(error.localizedDescription)"
        }
    }

    func processIncrementalAssets(
        _ assets: [PhotoAssetRecord],
        forceReanalysis: Bool = false
    ) async throws -> Bool {
        let pending: [PhotoAssetRecord]
        if forceReanalysis {
            pending = assets
        } else {
            pending = try await pendingAssets(from: assets)
        }
        syncLogger.info("새 사진 동기화를 시작합니다. pendingCount=\(pending.count)")
        guard !pending.isEmpty else {
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            syncLogger.info("새 사진이 없습니다.")
            return false
        }

        isAnalyzingAssets = true
        analysisPhase = .preparing
        analysisLifecycleEvent = .started(UUID())
        syncProgress = AnalysisProgress(total: pending.count)
        currentSyncHeads = []
        currentSyncClassifications = []
        defer {
            isAnalyzingAssets = false
            analysisPhase = .completed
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
        try ensureForegroundAnalysisAllowed()
        try await inference.prepareModels()
        try ensureForegroundAnalysisAllowed()
        analysisPhase = .organizing
        try await analysisPipeline.analyzeAssetWindows(pending) { window in
            for result in window.assets {
                try ensureForegroundAnalysisAllowed()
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
        try ensureForegroundAnalysisAllowed()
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
            dataRevision &+= 1
        }
        syncLogger.info("새 사진 동기화를 완료했습니다. assets=\(pending.count), matchedHeads=\(matchedHeadCount), unresolvedHeads=\(unresolvedHeadCount), noHeadAssets=\(noHeadAssetCount), skipped=\(self.syncProgress.skipped), failures=\(self.syncProgress.failed)")
        analysisPhase = .completed
        analysisLifecycleEvent = .completed(
            UUID(),
            hasNewReviewItems: unresolvedHeadCount > 0
        )
        return !analysisUpdates.isEmpty
    }

    private func ensureForegroundAnalysisAllowed() throws {
        guard isSceneActive else { throw CancellationError() }
        try Task.checkCancellation()
    }

    private func scheduleDuplicateImageRefreshAfterPhotoProcessing() {
        automaticDuplicateImageRefreshGeneration &+= 1
        let generation = automaticDuplicateImageRefreshGeneration
        automaticDuplicateImageRefreshTask?.cancel()
        automaticDuplicateImageRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if generation == self.automaticDuplicateImageRefreshGeneration {
                    self.automaticDuplicateImageRefreshTask = nil
                }
            }
            await Task.yield()
            if let activeSyncTask = self.activeSyncTask {
                await activeSyncTask.value
            }
            guard !Task.isCancelled,
                  generation == self.automaticDuplicateImageRefreshGeneration else {
                return
            }
            await self.refreshDuplicateImages()
        }
    }

}
