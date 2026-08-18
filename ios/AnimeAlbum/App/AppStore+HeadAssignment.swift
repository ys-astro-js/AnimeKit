import Foundation
import OSLog
import UIKit

enum HeadAssignmentMutationResult: Equatable {
    case changed(Set<UUID>)
    case unchanged
    case failed

    var succeeded: Bool {
        if case .failed = self {
            return false
        }
        return true
    }

    var didChange: Bool {
        if case .changed = self {
            return true
        }
        return false
    }
}

@MainActor
extension AppStore {
    func reassignHead(_ headID: UUID, to characterID: UInt64?) async {
        _ = await reassignHeads([headID], to: characterID)
    }

    func reassignHeads(
        _ headIDs: Set<UUID>,
        to characterID: UInt64?
    ) async -> HeadAssignmentMutationResult {
        guard !isBusy, !headIDs.isEmpty else { return .failed }
        if let characterID,
           !characters.contains(where: { $0.id == characterID }) {
            return .failed
        }
        let selectedHeads = heads.filter { headIDs.contains($0.id) }
        guard !selectedHeads.isEmpty else { return .failed }
        if selectedHeads.allSatisfy({ $0.characterID == characterID }) {
            return .unchanged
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

            if let characterID,
               var target = characters.first(where: { $0.id == characterID }) {
                let albumID = try await photos.createOrFetchAlbum(
                    label: target.label,
                    knownIdentifier: target.albumIdentifier
                )
                try await photos.addAssets(
                    assetIdentifiers,
                    toAlbum: albumID
                )
                if target.albumIdentifier != albumID {
                    target.albumIdentifier = albumID
                    _ = try await repository.saveCharacters([target])
                }
            }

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
            return .changed(Set(selectedHeads.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return .failed
        }
    }

    func finishReassignment(
        assetIdentifiers: Set<String>,
        previousCharacterIDs: Set<UInt64>,
        characterID: UInt64?
    ) async throws {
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
        await reloadPersistedData(preservingUnresolvedClusters: true)
        await refreshUnresolvedClusters()
    }

    func renameCharacter(_ characterID: UInt64, to proposedLabel: String) async -> Bool {
        let label = CharacterRecord.normalizedLabel(proposedLabel)
        guard !isBusy,
              !label.isEmpty,
              var character = characters.first(where: { $0.id == characterID }) else {
            return false
        }
        let hasDuplicateLabel = CharacterRecord.hasDuplicateLabel(
            label,
            among: characters,
            excluding: characterID
        )
        guard !hasDuplicateLabel else {
            errorMessage = "이미 등록된 이름입니다."
            return false
        }
        guard character.label != label else { return true }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }

        let previousLabel = character.label
        do {
            if let albumIdentifier = character.albumIdentifier {
                try await photos.renameAlbum(albumIdentifier, to: label)
            }
            character.label = label
            _ = try await repository.saveCharacters([character])
            await reloadPersistedData()
            return true
        } catch {
            if let albumIdentifier = character.albumIdentifier {
                do {
                    try await photos.renameAlbum(
                        albumIdentifier,
                        to: previousLabel
                    )
                } catch {
                    logRecoveryFailure("앨범 이름 복원", error: error)
                }
            }
            errorMessage = "앨범 이름 변경 실패: \(error.localizedDescription)"
            await reloadPersistedData()
            return false
        }
    }

    func deleteCharacterAlbum(_ characterID: UInt64) async -> Bool {
        guard !isBusy,
              let character = characters.first(where: {
                  $0.id == characterID
              }) else {
            return false
        }

        let memberHeadIDs = Set(
            headsByCharacterID[characterID, default: []].map(\.id)
        )
        isUpdatingUnresolved = true
        errorMessage = nil
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            try await repository.deleteCharacter(characterID)
            do {
                if let albumIdentifier = character.albumIdentifier {
                    try await photos.deleteAlbum(albumIdentifier)
                }
            } catch {
                do {
                    _ = try await repository.saveCharacters([character])
                } catch {
                    logRecoveryFailure("캐릭터 레코드 복원", error: error)
                }
                do {
                    try await repository.replaceCharacterAssignments(
                        Dictionary(
                            uniqueKeysWithValues: memberHeadIDs.map {
                                ($0, Optional(characterID))
                            }
                        )
                    )
                } catch {
                    logRecoveryFailure("캐릭터 할당 복원", error: error)
                }
                throw error
            }
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch is CancellationError {
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return false
        } catch {
            errorMessage = "캐릭터 삭제 실패: \(error.localizedDescription)"
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return false
        }
    }

    func deleteCharacterAssets(_ assetIdentifiers: Set<String>) async -> Bool {
        guard !isBusy, !assetIdentifiers.isEmpty else { return false }

        isUpdatingUnresolved = true
        errorMessage = nil
        defer {
            isUpdatingUnresolved = false
            scheduleQueuedSyncIfNeeded()
        }

        do {
            try await photos.deleteAssets(assetIdentifiers)
            let affectedCharacterIDs = try await repository.removeAssets(
                assetIdentifiers
            )
            for characterID in affectedCharacterIDs {
                try await refreshCharacter(characterID)
            }
            syncResults.removeAll {
                assetIdentifiers.contains($0.assetIdentifier)
            }
            await reloadPersistedData()
            await refreshUnresolvedClusters()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = "사진 삭제 실패: \(error.localizedDescription)"
            do {
                try await reconcileDeletedAssets()
            } catch {
                logRecoveryFailure("사진 삭제 상태 조정", error: error)
            }
            return false
        }
    }

}
