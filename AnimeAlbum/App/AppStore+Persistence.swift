import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
    func reloadPersistedData() async {
        do {
            let snapshot = try await repository.snapshot()
            characters = snapshot.characters
            heads = snapshot.heads
            photoRecords = snapshot.photos
            rebuildDerivedIndexes()
        } catch { errorMessage = error.localizedDescription }
    }

    func refreshUnresolvedClusters() async {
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

    func rebuildDerivedIndexes() {
        headsByID = Dictionary(uniqueKeysWithValues: heads.map { ($0.id, $0) })
        unresolvedHeads = heads.filter { $0.characterID == nil }
        headsByCharacterID = Dictionary(
            grouping: heads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: \.0
        ).mapValues { $0.map(\.1) }
        assetsByCharacterID = headsByCharacterID.mapValues { members in
            var assetOrder: [String] = []
            var headsByAsset: [String: [HeadDetection]] = [:]
            for head in members {
                if headsByAsset[head.assetIdentifier] == nil {
                    assetOrder.append(head.assetIdentifier)
                }
                headsByAsset[head.assetIdentifier, default: []].append(head)
            }
            return assetOrder.compactMap { assetIdentifier in
                headsByAsset[assetIdentifier].map {
                    CharacterAlbumAsset(
                        assetIdentifier: assetIdentifier,
                        heads: $0
                    )
                }
            }
        }
        headsByAssetIdentifier = Dictionary(grouping: heads, by: \.assetIdentifier)
        characterImageCounts = assetsByCharacterID.mapValues(\.count)
        characterLabelsByID = Dictionary(
            uniqueKeysWithValues: characters.map { ($0.id, $0.label) }
        )
    }

    func scheduleQueuedSyncIfNeeded() {
        guard syncRequestedWhileBusy else { return }
        Task { [weak self] in
            await self?.syncNewAssets()
        }
    }
}
