import Foundation
import Observation
import OSLog
import UIKit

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
                await self?.syncNewAssets()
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

    func resetAlbumDatabase() async {
        guard !isBusy else { return }
        isResettingAlbumDatabase = true
        defer {
            isResettingAlbumDatabase = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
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
        } catch {
            errorMessage = "앨범 DB 초기화 실패: \(error.localizedDescription)"
        }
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
