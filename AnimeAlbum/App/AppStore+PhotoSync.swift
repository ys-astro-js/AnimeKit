import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
    func syncNewAssets(
        allowDuringInitialPreparation: Bool = false
    ) async {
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
        let latestAccess = await photos.authorizationStatus()
        access = latestAccess
        guard latestAccess == .full else { return }
        guard !isBusy else {
            syncRequestedWhileBusy = true
            return
        }
        isSyncing = true
        syncRequestedWhileBusy = false
        defer {
            isSyncing = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            guard !Task.isCancelled else { return }
            try await syncNewAssetsOnce()
            guard !Task.isCancelled else { return }
            await refreshDuplicateImages(afterPhotoOrganization: true)
        } catch is CancellationError {
            syncRequestedWhileBusy = false
        } catch {
            syncLogger.error("새 사진 동기화에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "새 사진 동기화 실패: \(error.localizedDescription)"
        }
    }

    func syncNewAssetsOnce() async throws {
        guard !Task.isCancelled else { return }
        try await reconcileDeletedAssets()

        let retryIdentifiers = photoRecords.compactMap { photo in
            switch photo.state {
            case .pending, .processing:
                photo.id
            case .processed, .skippedCloudOnly, .failed:
                nil
            }
        }
        if !retryIdentifiers.isEmpty {
            guard !Task.isCancelled else { return }
            let retryAssets = try await photos.assets(
                identifiers: retryIdentifiers
            )
            try await processIncrementalAssets(retryAssets)
        }

        guard var cursor = try await repository.syncCursor() else {
            await establishSyncBaselineIfNeeded()
            return
        }

        while true {
            guard !Task.isCancelled else { return }
            let assets = try await photos.assetsCreated(
                after: cursor
            )
            guard !assets.isEmpty else { break }
            try await processIncrementalAssets(assets)
            guard let advanced = Self.advancedCursor(cursor, through: assets) else {
                break
            }
            cursor = advanced
            try await repository.saveSyncCursor(cursor)
        }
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
        defer {
            isSyncing = false
            scheduleQueuedSyncIfNeeded()
        }
        do {
            try await reconcileDeletedAssets()
            guard !Task.isCancelled else { return }
            let assets = try await photos.assets(
                identifiers: assetIdentifiers
            )
            try await processIncrementalAssets(assets)
            guard !Task.isCancelled else { return }
            await refreshDuplicateImages(afterPhotoOrganization: true)
        } catch {
            syncLogger.error("선택한 사진 추가에 실패했습니다. error=\(error.localizedDescription, privacy: .public)")
            errorMessage = "사진 추가 실패: \(error.localizedDescription)"
        }
    }

    func processIncrementalAssets(_ assets: [PhotoAssetRecord]) async throws {
        let pending = try await pendingAssets(from: assets)
        syncLogger.info("새 사진 동기화를 시작합니다. pendingCount=\(pending.count)")
        guard !pending.isEmpty else {
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            syncLogger.info("새 사진이 없습니다.")
            return
        }

        isAnalyzingAssets = true
        analysisLifecycleEvent = .started(UUID())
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
        try await analysisPipeline.analyzeAssetWindows(pending) { window in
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
            dataRevision &+= 1
        }
        syncLogger.info("새 사진 동기화를 완료했습니다. assets=\(pending.count), matchedHeads=\(matchedHeadCount), unresolvedHeads=\(unresolvedHeadCount), noHeadAssets=\(noHeadAssetCount), skipped=\(self.syncProgress.skipped), failures=\(self.syncProgress.failed)")
        analysisLifecycleEvent = .completed(UUID())
    }

}
