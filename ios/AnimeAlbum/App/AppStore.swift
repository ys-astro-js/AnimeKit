import Foundation
import Observation
import OSLog
import UIKit

private struct CharacterAlbumResetBackup: Sendable {
    let character: CharacterRecord
    let assetIdentifiers: Set<String>
}

@MainActor
@Observable
final class AppStore {
    var access: PhotoLibraryAccess = .notDetermined
    var isSyncing = false
    var isAnalyzingAssets = false
    var analysisPhase = AnalysisPhase.completed
    var analysisLifecycleEvent = AnalysisLifecycleEvent.idle
    var syncProgress = AnalysisProgress()
    var currentSyncHeads: [HeadDetection] = []
    var currentSyncClassifications: [LiveHeadClassification] = []
    var syncResults: [LiveAssetClassificationResult] = []
    var heads: [HeadDetection] = []
    var unresolvedHeads: [HeadDetection] = []
    var headsByID: [UUID: HeadDetection] = [:]
    var headsByCharacterID: [UInt64: [HeadDetection]] = [:]
    var assetsByCharacterID: [UInt64: [CharacterAlbumAsset]] = [:]
    var characterImageCounts: [UInt64: Int] = [:]
    var characterLabelsByID: [UInt64: String] = [:]
    var unresolvedClusters: [ClusterResult] = []
    var characters: [CharacterRecord] = []
    var photoRecords: [PhotoAssetRecord] = []
    var duplicateImageGroups: [DuplicateImageGroup] = []
    var isLoadingDuplicateImages = false
    var hasDuplicateImageScanError = false
    var isClusteringUnresolved = false
    var isUpdatingUnresolved = false
    var isResettingAlbumDatabase = false
    var isMergingDuplicateImages = false
    var isImportingCharacterData = false
    var errorMessage: String?
    var dataRevision = 0
    var isPreparingInitialContent = true

    let inference: any InferenceEngine
    let clustering: any ClusteringService
    let repository: any CharacterRepository
    let photos: any PhotoLibraryService
    let analysisPipeline: AssetAnalysisPipeline
    let syncLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeKit",
        category: "PhotoSync"
    )
    var hasStarted = false
    var isSceneActive = true
    var syncRequestedWhileBusy = false
    var headsByAssetIdentifier: [String: [HeadDetection]] = [:]
    @ObservationIgnored var duplicateImageScanGeneration = 0
    @ObservationIgnored var automaticDuplicateImageRefreshGeneration = 0
    @ObservationIgnored var automaticDuplicateImageRefreshTask: Task<Void, Never>?
    @ObservationIgnored var activeSyncTask: Task<Void, Never>?

    init(
        inference: any InferenceEngine,
        clustering: any ClusteringService,
        repository: any CharacterRepository,
        photos: any PhotoLibraryService,
        initialAccess: PhotoLibraryAccess = .notDetermined
    ) {
        access = initialAccess
        self.inference = inference
        self.clustering = clustering
        self.repository = repository
        self.photos = photos
        analysisPipeline = AssetAnalysisPipeline(
            inference: inference,
            photos: photos
        )
    }

    var isBusy: Bool {
        isSyncing
            || isClusteringUnresolved
            || isUpdatingUnresolved
            || isResettingAlbumDatabase
            || isMergingDuplicateImages
            || isImportingCharacterData
    }

    var hasAnalysisReview: Bool {
        syncProgress.total > 0 || !syncResults.isEmpty
    }

    func logRecoveryFailure(_ operation: String, error: Error) {
        syncLogger.error(
            "복구 작업에 실패했습니다. operation=\(operation, privacy: .public), error=\(error.localizedDescription, privacy: .public)"
        )
    }

    func setSceneActive(_ isActive: Bool) {
        guard isSceneActive != isActive else {
            if isActive {
                scheduleQueuedSyncIfNeeded()
            }
            return
        }

        isSceneActive = isActive
        if isActive {
            scheduleQueuedSyncIfNeeded()
        } else {
            if activeSyncTask != nil || isSyncing {
                syncRequestedWhileBusy = true
            }
            activeSyncTask?.cancel()
        }
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        defer {
            isPreparingInitialContent = false
            scheduleQueuedSyncIfNeeded()
        }
        access = await photos.authorizationStatus()
        await reloadPersistedData()
        await establishSyncBaselineIfNeeded()
        await photos.startObservingChanges { [weak self] in
            Task { @MainActor in
                self?.requestPhotoSync()
            }
        }
        if unresolvedClusters.isEmpty,
           !UnresolvedClustering.candidates(in: heads).isEmpty {
            await Task.yield()
            await refreshUnresolvedClusters()
        }
        guard !Task.isCancelled else { return }
        await syncNewAssets(allowDuringInitialPreparation: true)
    }

    func requestAccess() async {
        isPreparingInitialContent = true
        defer {
            isPreparingInitialContent = false
            scheduleQueuedSyncIfNeeded()
        }
        access = await photos.requestFullAccess()
        if access == .full {
            await establishSyncBaselineIfNeeded()
            await syncNewAssets(allowDuringInitialPreparation: true)
        }
    }

    func resetCharacterData() async {
        await resetCharacterData(deletingCharacterAlbums: false)
    }

    func resetCharacterAlbums() async {
        await resetCharacterData(deletingCharacterAlbums: true)
    }

    private func resetCharacterData(
        deletingCharacterAlbums: Bool
    ) async {
        guard !isBusy else { return }
        isResettingAlbumDatabase = true
        errorMessage = nil
        let albumBackups = deletingCharacterAlbums
            ? characterAlbumResetBackups()
            : []
        var didDeleteCharacterAlbums = false
        defer {
            isResettingAlbumDatabase = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            if deletingCharacterAlbums {
                try await photos.deleteAlbums(
                    Set(
                        albumBackups.compactMap(
                            \.character.albumIdentifier
                        )
                    )
                )
                didDeleteCharacterAlbums = true
            }
            try await repository.resetAlbumDatabase(
                at: PhotoSyncCursor(
                    creationDate: Date(),
                    processedIdentifiersAtDate: []
                )
            )

            characters = []
            heads = []
            photoRecords = []
            duplicateImageGroups = []
            isLoadingDuplicateImages = false
            hasDuplicateImageScanError = false
            duplicateImageScanGeneration &+= 1
            automaticDuplicateImageRefreshGeneration &+= 1
            automaticDuplicateImageRefreshTask?.cancel()
            automaticDuplicateImageRefreshTask = nil
            unresolvedClusters = []
            syncProgress = AnalysisProgress()
            currentSyncHeads = []
            currentSyncClassifications = []
            syncResults = []
            analysisPhase = .completed
            analysisLifecycleEvent = .idle
            rebuildDerivedIndexes()
        } catch is CancellationError {
            if didDeleteCharacterAlbums {
                await restoreCharacterAlbums(afterFailedReset: albumBackups)
            }
            return
        } catch {
            let operation = deletingCharacterAlbums
                ? "앨범 초기화"
                : "캐릭터 데이터 초기화"
            if didDeleteCharacterAlbums {
                await restoreCharacterAlbums(afterFailedReset: albumBackups)
            }
            errorMessage = "\(operation) 실패: \(error.localizedDescription)"
        }
    }

    private func characterAlbumResetBackups()
        -> [CharacterAlbumResetBackup] {
        characters.compactMap { character in
            guard character.albumIdentifier != nil else { return nil }
            return CharacterAlbumResetBackup(
                character: character,
                assetIdentifiers: Set(
                    assetsByCharacterID[character.id, default: []]
                        .map(\.assetIdentifier)
                )
            )
        }
    }

    private func restoreCharacterAlbums(
        afterFailedReset backups: [CharacterAlbumResetBackup]
    ) async {
        var restoredCharacters: [CharacterRecord] = []
        restoredCharacters.reserveCapacity(backups.count)

        for backup in backups {
            var character = backup.character
            do {
                let albumIdentifier = try await photos.createOrFetchAlbum(
                    label: character.label,
                    knownIdentifier: nil
                )
                character.albumIdentifier = albumIdentifier
                do {
                    try await photos.addAssets(
                        backup.assetIdentifiers,
                        toAlbum: albumIdentifier
                    )
                } catch {
                    logRecoveryFailure("앨범 사진 복원", error: error)
                }
            } catch {
                character.albumIdentifier = nil
                logRecoveryFailure("앨범 복원", error: error)
            }
            restoredCharacters.append(character)
        }

        do {
            _ = try await repository.saveCharacters(restoredCharacters)
        } catch {
            logRecoveryFailure("앨범 식별자 복원", error: error)
        }
        await reloadPersistedData()
    }

    func importCharacterData(
        _ archive: CharacterDataArchive,
        mode: CharacterDataImportMode
    ) async -> Bool {
        guard !isBusy else { return false }
        isImportingCharacterData = true
        errorMessage = nil
        defer {
            isImportingCharacterData = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            try await repository.importCharacterData(archive, mode: mode)
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = "캐릭터 데이터 불러오기 실패: \(error.localizedDescription)"
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return false
        }
    }

}

enum AnalysisLifecycleEvent: Hashable {
    case idle
    case started(UUID)
    case completed(UUID, hasNewReviewItems: Bool)

    var isStarted: Bool {
        if case .started = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var hasNewReviewItems: Bool {
        guard case let .completed(_, hasNewReviewItems) = self else {
            return false
        }
        return hasNewReviewItems
    }
}
