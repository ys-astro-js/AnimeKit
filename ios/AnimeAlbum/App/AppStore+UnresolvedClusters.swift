import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
    func assignUnresolvedCluster(
        _ clusterID: Int,
        headIDs selectedHeadIDs: Set<UUID>,
        to characterID: UInt64
    ) async -> HeadAssignmentMutationResult {
        guard !isBusy,
              let cluster = unresolvedClusters.first(where: { $0.id == clusterID }),
              var character = characters.first(where: { $0.id == characterID }) else {
            return .failed
        }
        let headIDs = Set(cluster.headIDs).intersection(selectedHeadIDs)
        let members = heads.filter {
            headIDs.contains($0.id) && $0.characterID == nil
        }
        guard !members.isEmpty else { return .failed }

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
            await reloadPersistedData(preservingUnresolvedClusters: true)
            await refreshUnresolvedClusters()
            return .changed(Set(members.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
            return .failed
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
            await reloadPersistedData(preservingUnresolvedClusters: true)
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
        guard !separatedHeadIDs.isEmpty, clusterHeadIDs.count > 1 else {
            return false
        }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
        do {
            let assignments: [UUID: UUID?]
            if remainingHeadIDs.isEmpty {
                assignments = Dictionary(
                    uniqueKeysWithValues: separatedHeadIDs.map {
                        ($0, Optional(UUID()))
                    }
                )
            } else {
                let separatedGroupID = UUID()
                let remainingGroupID = UUID()
                assignments = Dictionary(
                    uniqueKeysWithValues:
                        separatedHeadIDs.map {
                            ($0, Optional(separatedGroupID))
                        }
                        + remainingHeadIDs.map {
                            ($0, Optional(remainingGroupID))
                        }
                )
            }
            try await repository.replaceUnresolvedGroupAssignments(assignments)
            await reloadPersistedData(preservingUnresolvedClusters: true)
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
    ) async -> HeadAssignmentMutationResult {
        guard let cluster = unresolvedClusters.first(where: {
            $0.id == clusterID
        }) else { return .failed }
        let headIDs = Set(cluster.headIDs).intersection(selectedHeadIDs)
        let unresolvedHeadIDs = Set(
            heads.lazy
                .filter { $0.characterID == nil }
                .map(\.id)
        )
        return await registerCharacter(
            headIDs: headIDs.intersection(unresolvedHeadIDs),
            label: label
        )
    }

    func registerCharacter(
        headIDs selectedHeadIDs: Set<UUID>,
        label: String
    ) async -> HeadAssignmentMutationResult {
        let label = CharacterRecord.normalizedLabel(label)
        guard !isBusy, !label.isEmpty else { return .failed }
        if let existingCharacter = CharacterRecord.matchingLabel(
            label,
            among: characters
        ) {
            return await reassignHeads(
                selectedHeadIDs,
                to: existingCharacter.id
            )
        }
        let members = characterRegistrationMembers(for: selectedHeadIDs)
        guard !members.isEmpty else { return .failed }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }
        do {
            let previousCharacterIDs = Set(members.compactMap(\.characterID))
            let assetIdentifiers = Set(members.map(\.assetIdentifier))
            guard let representative = try await representativeHead(in: members)
            else {
                return .failed
            }
            let albumID = try await photos.createOrFetchAlbum(
                label: label,
                knownIdentifier: nil
            )
            try await photos.addAssets(
                assetIdentifiers,
                toAlbum: albumID
            )
            var character = CharacterRecord(
                id: 0,
                label: label,
                representativeAssetIdentifier: representative.assetIdentifier,
                representativeHeadID: representative.id,
                mergedEmbedding: VectorMath.mergedEmbedding(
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
            try await finishReassignment(
                assetIdentifiers: assetIdentifiers,
                previousCharacterIDs: previousCharacterIDs,
                characterID: character.id
            )
            return .changed(Set(members.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return .failed
        }
    }

    func representativeHead(
        forCharacterRegistrationHeadIDs selectedHeadIDs: Set<UUID>
    ) async throws -> HeadDetection? {
        try await representativeHead(
            in: characterRegistrationMembers(for: selectedHeadIDs)
        )
    }

    private func characterRegistrationMembers(
        for selectedHeadIDs: Set<UUID>
    ) -> [HeadDetection] {
        heads.filter {
            selectedHeadIDs.contains($0.id)
                && $0.embedding.count == AppConstants.embeddingDimensions
        }
    }

    private func representativeHead(
        in members: [HeadDetection]
    ) async throws -> HeadDetection? {
        guard !members.isEmpty else { return nil }
        let distances = try await inference.pairwiseDistances(
            for: members.map(\.embedding)
        )
        let medoid = VectorMath.medoidIndex(
            in: Array(members.indices),
            distances: distances
        )
        return members[medoid]
    }

    func makeUnresolvedCluster(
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
            mergedEmbedding: VectorMath.mergedEmbedding(members.map(\.embedding))
        )
    }

}
