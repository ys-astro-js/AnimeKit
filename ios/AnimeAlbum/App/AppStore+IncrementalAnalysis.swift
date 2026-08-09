import Foundation
import OSLog
import UIKit

@MainActor
extension AppStore {
    func processIncrementalAnalyzedAsset(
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
            await saveFailureCheckpoint(
                asset: asset,
                state: state,
                message: failure.message
            )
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
                    $0 <= AppConstants.headToCharacterMergedThreshold
                } ?? false
                var matchedAlbumID: String?
                if isMatched, var nearestCharacter {
                    head.characterID = nearestCharacter.id
                    if nearestCharacter.albumIdentifier == nil {
                        nearestCharacter.albumIdentifier = try await photos
                            .createOrFetchAlbum(
                                label: nearestCharacter.label,
                                knownIdentifier: nil
                            )
                        _ = try await repository.saveCharacters([
                            nearestCharacter,
                        ])
                    }
                    matchedAlbumID = nearestCharacter.albumIdentifier
                }
                currentSyncHeads[index] = head
                currentSyncClassifications.append(LiveHeadClassification(
                    id: head.id,
                    ordinal: index + 1,
                    matchedLabel: isMatched ? nearestCharacter?.label : nil
                ))
                if let albumID = matchedAlbumID {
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
            await saveFailureCheckpoint(
                asset: asset,
                state: .failed,
                message: error.localizedDescription
            )
            return IncrementalAssetOutcome(state: .failed)
        }
    }

    private func saveFailureCheckpoint(
        asset: PhotoAssetRecord,
        state: ProcessingState,
        message: String
    ) async {
        do {
            try await repository.savePhoto(PhotoAssetRecord(
                id: asset.id,
                creationDate: asset.creationDate,
                modificationDate: asset.modificationDate,
                state: state,
                errorMessage: message
            ))
        } catch {
            syncLogger.error(
                "분석 실패 체크포인트 저장에 실패했습니다. assetID=\(asset.id, privacy: .private(mask: .hash)), error=\(error.localizedDescription, privacy: .public)"
            )
        }
    }

    func refreshCharacter(_ characterID: UInt64) async throws {
        guard var character = try await repository.character(id: characterID) else {
            return
        }
        let members = try await repository.heads(characterID: characterID)
        guard !members.isEmpty else {
            try await repository.deleteCharacter(characterID)
            return
        }
        character.mergedEmbedding = VectorMath.mergedEmbedding(members.map(\.embedding))
        let distances = try await inference.pairwiseDistances(for: members.map(\.embedding))
        let medoid = VectorMath.medoidIndex(in: Array(members.indices), distances: distances)
        character.representativeHeadID = members[medoid].id
        character.representativeAssetIdentifier = members[medoid].assetIdentifier
        character.memberHeadIDs = members.map(\.id)
        _ = try await repository.saveCharacters([character])
    }

}
