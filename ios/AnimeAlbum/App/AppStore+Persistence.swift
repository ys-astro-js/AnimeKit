import Foundation
import UIKit

@MainActor
extension AppStore {
    func reloadPersistedData(
        preservingUnresolvedClusters: Bool = false
    ) async {
        do {
            let snapshot = try await repository.snapshot(
                unresolvedClusteringVersion: clustering.persistenceVersion
            )
            characters = snapshot.characters
            heads = snapshot.heads
            photoRecords = snapshot.photos
            duplicateImageGroups = snapshot.duplicateImageGroups
            if !preservingUnresolvedClusters {
                unresolvedClusters = snapshot.unresolvedClusters
            }
            rebuildDerivedIndexes()
        } catch { errorMessage = error.localizedDescription }
    }

    func refreshUnresolvedClusters() async {
        let candidates = UnresolvedClustering.candidates(in: heads)
        guard !candidates.isEmpty else {
            unresolvedClusters = []
            dataRevision &+= 1
            do {
                try await repository.replaceUnresolvedClusters(
                    [],
                    persistenceVersion: clustering.persistenceVersion
                )
            } catch {
                errorMessage = "검토 필요 캐시 저장 실패: \(error.localizedDescription)"
            }
            return
        }

        isClusteringUnresolved = true
        defer {
            isClusteringUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
        do {
            try Task.checkCancellation()
            let automaticCandidates = candidates.filter {
                $0.unresolvedGroupID == nil
            }
            var clusters: [ClusterResult] = []
            if !automaticCandidates.isEmpty {
                let distances = try await inference.pairwiseDistances(
                    for: automaticCandidates.map(\.embedding)
                )
                try Task.checkCancellation()
                clusters = try await clustering.cluster(
                    heads: automaticCandidates,
                    distances: distances
                )
                try Task.checkCancellation()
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
            clusters = await clustersWithCharacterMatches(clusters)
            try Task.checkCancellation()
            clusters = try await mergingClustersWithSameCharacterMatch(
                clusters
            )
            clusters = await clustersWithCharacterMatches(clusters)
            try Task.checkCancellation()
            clusters = await clustersOrderedForDisplay(clusters)
            try Task.checkCancellation()
            do {
                try await repository.replaceUnresolvedClusters(
                    clusters,
                    persistenceVersion: clustering.persistenceVersion
                )
            } catch {
                unresolvedClusters = clusters
                dataRevision &+= 1
                errorMessage = "검토 필요 캐시 저장 실패: \(error.localizedDescription)"
                return
            }
            unresolvedClusters = clusters
            dataRevision &+= 1
        } catch is CancellationError {
            return
        } catch {
            unresolvedClusters = []
            dataRevision &+= 1
            errorMessage = "검토 필요 캐릭터 클러스터링 실패: \(error.localizedDescription)"
        }
    }

    private func clustersWithCharacterMatches(
        _ clusters: [ClusterResult]
    ) async -> [ClusterResult] {
        let clusterSnapshot = clusters
        let characterSnapshot = characters
        return await Task.detached(priority: .userInitiated) {
            clusterSnapshot.map { cluster in
                var cluster = cluster
                cluster.characterMatch = UnresolvedClustering.characterMatch(
                    for: cluster.mergedEmbedding,
                    querySupport: cluster.headIDs.count,
                    among: characterSnapshot
                )
                return cluster
            }
        }.value
    }

    private func clustersOrderedForDisplay(
        _ clusters: [ClusterResult]
    ) async -> [ClusterResult] {
        let clusterSnapshot = clusters
        return await Task.detached(priority: .userInitiated) {
            UnresolvedClustering.suggestionsFirstBySimilarity(clusterSnapshot)
        }.value
    }

    private func mergingClustersWithSameCharacterMatch(
        _ clusters: [ClusterResult]
    ) async throws -> [ClusterResult] {
        let manuallyGroupedHeadIDs = Set(
            heads.lazy
                .filter { $0.unresolvedGroupID != nil }
                .map(\.id)
        )
        let groups = UnresolvedClustering.groupsByCharacterMatch(
            in: clusters,
            manuallyGroupedHeadIDs: manuallyGroupedHeadIDs
        )
        var mergedClusters: [ClusterResult] = []
        mergedClusters.reserveCapacity(groups.count)

        for group in groups {
            guard group.count > 1 else {
                mergedClusters.append(contentsOf: group)
                continue
            }

            let headIDs = group.flatMap(\.headIDs)
            let members = headIDs.compactMap { headsByID[$0] }
            guard members.count == headIDs.count,
                  let clusterID = group.map(\.id).min() else {
                mergedClusters.append(contentsOf: group)
                continue
            }
            mergedClusters.append(
                try await makeUnresolvedCluster(
                    id: clusterID,
                    members: members
                )
            )
        }
        return mergedClusters
    }

    func pendingAssets(from assets: [PhotoAssetRecord]) async throws -> [PhotoAssetRecord] {
        try await repository.assetsNeedingProcessing(assets)
    }

    func reconcileDeletedAssets() async throws {
        let tracked = Set(photoRecords.map(\.id))
        guard !tracked.isEmpty else { return }
        let existing = try await photos.existingAssetIdentifiers(tracked)
        let removed = tracked.subtracting(existing)
        guard !removed.isEmpty else { return }
        let affected = try await repository.removeAssets(removed)
        for characterID in affected { try await refreshCharacter(characterID) }
        syncResults.removeAll { removed.contains($0.assetIdentifier) }
        await reloadPersistedData()
        await refreshUnresolvedClusters()
    }

    func duplicateImageScanGroups() async throws -> [DuplicateImageGroup] {
        let identifiers = Array(
            Set(heads.map(\.assetIdentifier))
        ).sorted()
        guard !identifiers.isEmpty else {
            return []
        }

        let details = try await photos.assetDetails(identifiers: identifiers)
        let detailsByIdentifier = Dictionary(
            uniqueKeysWithValues: details.map { ($0.assetIdentifier, $0) }
        )
        let detailedIdentifiers = identifiers.filter {
            detailsByIdentifier[$0] != nil
        }
        let assets = try await photos.assets(
            identifiers: detailedIdentifiers
        )
        let assetsByIdentifier = Dictionary(
            uniqueKeysWithValues: assets.map { ($0.id, $0) }
        )
        let availableIdentifiers = detailedIdentifiers.filter {
            assetsByIdentifier[$0] != nil
        }
        let maximumConcurrentPDQCount = 8
        let pdqPreheatCount = maximumConcurrentPDQCount * 4
        let availableAssets = availableIdentifiers.compactMap {
            assetsByIdentifier[$0]
        }
        var photoHashes = try await repository.duplicateImageHashes(
            for: availableAssets
        )
        photoHashes.reserveCapacity(availableIdentifiers.count)
        let cachedIdentifiers = Set(photoHashes.map(\.assetIdentifier))
        let identifiersNeedingHash = availableIdentifiers.filter {
            !cachedIdentifiers.contains($0)
        }
        var preheatedEnd = min(
            pdqPreheatCount,
            identifiersNeedingHash.count
        )
        if preheatedEnd > 0 {
            await photos.startCachingPDQImages(
                for: Array(identifiersNeedingHash[..<preheatedEnd])
            )
        }
        for batchStart in stride(
            from: 0,
            to: identifiersNeedingHash.count,
            by: maximumConcurrentPDQCount
        ) {
            let batchEnd = min(
                batchStart + maximumConcurrentPDQCount,
                identifiersNeedingHash.count
            )
            let batch = Array(
                identifiersNeedingHash[batchStart..<batchEnd]
            )
            do {
                let hashInputs = try await photos.pdqImages(for: batch)
                let newPhotoHashes = try await withThrowingTaskGroup(
                    of: PDQPhotoHash.self
                ) { group in
                    for input in hashInputs {
                        group.addTask(priority: .userInitiated) {
                            try Task.checkCancellation()
                            let hashValue = try PDQHasher.hash(input.image)
                            return PDQPhotoHash(
                                assetIdentifier: input.assetIdentifier,
                                hash: hashValue.hash,
                                quality: hashValue.quality
                            )
                        }
                    }
                    var hashes: [PDQPhotoHash] = []
                    hashes.reserveCapacity(batch.count)
                    for try await hash in group {
                        hashes.append(hash)
                    }
                    return hashes.sorted {
                        $0.assetIdentifier < $1.assetIdentifier
                    }
                }

                let newHashRecords = newPhotoHashes.map { photoHash in
                    PDQPhotoHashRecord(
                        photoHash: photoHash,
                        sourceModificationDate:
                            assetsByIdentifier[photoHash.assetIdentifier]?
                                .modificationDate
                    )
                }
                photoHashes.append(contentsOf: newPhotoHashes)
                try await repository.saveDuplicateImageHashes(
                    newHashRecords
                )
            } catch {
                await photos.stopCachingPDQImages(
                    for: Array(
                        identifiersNeedingHash[batchStart..<preheatedEnd]
                    )
                )
                throw error
            }
            await photos.stopCachingPDQImages(for: batch)
            let nextPreheatedEnd = min(
                preheatedEnd + batch.count,
                identifiersNeedingHash.count
            )
            if preheatedEnd < nextPreheatedEnd {
                await photos.startCachingPDQImages(
                    for: Array(
                        identifiersNeedingHash[
                            preheatedEnd..<nextPreheatedEnd
                        ]
                    )
                )
                preheatedEnd = nextPreheatedEnd
            }
        }

        let hashGroups = await Task.detached(priority: .userInitiated) {
            DuplicateImageDetector.groups(in: photoHashes)
        }.value
        return hashGroups.compactMap {
            group -> DuplicateImageGroup? in
            let assets = group.assetIdentifiers.compactMap {
                detailsByIdentifier[$0]
            }
            guard assets.count > 1 else { return nil }
            return DuplicateImageGroup(
                assets: assets,
                minimumSimilarity: group.minimumSimilarity
            )
        }
    }

    func refreshDuplicateImages() async {
        guard !isAnalyzingAssets,
              !isClusteringUnresolved,
              !isSyncing else {
            return
        }
        duplicateImageScanGeneration &+= 1
        let generation = duplicateImageScanGeneration
        guard access == .full else {
            duplicateImageGroups = []
            isLoadingDuplicateImages = false
            hasDuplicateImageScanError = false
            return
        }

        isLoadingDuplicateImages = true
        do {
            let groups = try await duplicateImageScanGroups()
            guard generation == duplicateImageScanGeneration,
                  !Task.isCancelled else {
                return
            }
            try await repository.replaceDuplicateImageGroups(groups)
            guard generation == duplicateImageScanGeneration,
                  !Task.isCancelled else {
                return
            }
            if duplicateImageGroups != groups {
                duplicateImageGroups = groups
            }
            hasDuplicateImageScanError = false
            isLoadingDuplicateImages = false
        } catch is CancellationError {
            guard generation == duplicateImageScanGeneration else { return }
            isLoadingDuplicateImages = false
        } catch {
            guard generation == duplicateImageScanGeneration else { return }
            hasDuplicateImageScanError = true
            isLoadingDuplicateImages = false
        }
    }

    func mergeDuplicateImages(
        in group: DuplicateImageGroup,
        keeping keeperIdentifier: String
    ) async -> Bool {
        let identifiers = Set(group.assets.map(\.assetIdentifier))
        guard !isBusy,
              identifiers.contains(keeperIdentifier),
              identifiers.count > 1 else {
            return false
        }
        let removedIdentifiers = identifiers.subtracting([keeperIdentifier])
        isMergingDuplicateImages = true
        errorMessage = nil
        defer {
            isMergingDuplicateImages = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            do {
                try await photos.deleteAssets(removedIdentifiers)
            } catch is CancellationError {
                return false
            }
            let affectedCharacterIDs = try await repository.removeAssets(
                removedIdentifiers
            )
            for characterID in affectedCharacterIDs {
                try await refreshCharacter(characterID)
            }
            syncResults.removeAll {
                removedIdentifiers.contains($0.assetIdentifier)
            }
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch {
            errorMessage = "중복 이미지 병합 실패: \(error.localizedDescription)"
            do {
                try await reconcileDeletedAssets()
            } catch {
                logRecoveryFailure("중복 이미지 삭제 상태 조정", error: error)
            }
            return false
        }
    }

    func rebuildDerivedIndexes() {
        let indexes = LibraryIndexes(heads: heads, characters: characters)
        headsByID = indexes.headsByID
        unresolvedHeads = indexes.unresolvedHeads
        headsByCharacterID = indexes.headsByCharacterID
        assetsByCharacterID = indexes.assetsByCharacterID
        headsByAssetIdentifier = indexes.headsByAssetIdentifier
        characterImageCounts = indexes.characterImageCounts
        characterLabelsByID = indexes.characterLabelsByID
        dataRevision &+= 1
    }

    func scheduleQueuedSyncIfNeeded() {
        guard !isPreparingInitialContent else { return }
        guard isSceneActive else { return }
        guard syncRequestedWhileBusy else { return }
        syncRequestedWhileBusy = false
        Task { @MainActor [weak self] in
            await Task.yield()
            await self?.syncNewAssets()
        }
    }
}
