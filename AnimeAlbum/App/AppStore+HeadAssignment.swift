import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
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

    func finishReassignment(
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

}

