import Foundation

struct AnalysisReviewSnapshotBuilder {
    static func make(
        input: AnalysisReviewSnapshotInput
    ) -> AnalysisReviewSnapshot {
        var results = input.results
        if let currentAssetIdentifier = input.currentAssetIdentifier,
           !results.contains(where: {
               $0.assetIdentifier == currentAssetIdentifier
           }) {
            results.append(LiveAssetClassificationResult(
                assetIdentifier: currentAssetIdentifier,
                heads: input.currentHeads,
                classifications: input.currentClassifications
            ))
        }
    
        let cards = results.map { result in
            let heads = result.heads.map {
                input.headsByID[$0.id] ?? $0
            }
            let classifications = heads.enumerated().map { index, head in
                LiveHeadClassification(
                    id: head.id,
                    ordinal: index + 1,
                    matchedLabel: head.characterID.flatMap {
                        input.characterLabelsByID[$0]
                    }
                )
            }
            return AnalysisReviewCard(
                assetIdentifier: result.assetIdentifier,
                heads: heads,
                classifications: classifications,
                aspectRatio: input.assetAspectRatiosByIdentifier[
                    result.assetIdentifier
                ] ?? AnalysisCarouselLayout.defaultAspectRatio
            )
        }
        let reviewHeads = cards.flatMap(\.heads)
        let reviewHeadsByID = Dictionary(
            uniqueKeysWithValues: reviewHeads.map { ($0.id, $0) }
        )
        let unresolvedHeadIDs = Set(
            reviewHeads.lazy
                .filter { $0.characterID == nil }
                .map(\.id)
        )
        let unresolvedGroups: [UnresolvedReviewGroup] =
            input.unresolvedClusters.compactMap {
                cluster -> UnresolvedReviewGroup? in
                guard cluster.headIDs.contains(
                    where: unresolvedHeadIDs.contains
                ) else {
                    return nil
                }
                let availableMembers = cluster.headIDs.compactMap {
                    headID -> HeadDetection? in
                    guard unresolvedHeadIDs.contains(headID) else {
                        return nil
                    }
                    return input.headsByID[headID] ?? reviewHeadsByID[headID]
                }
                guard !availableMembers.isEmpty else { return nil }
                let representative = availableMembers.first {
                    $0.id == cluster.representativeHeadID
                } ?? availableMembers[0]
                let members = UnresolvedClustering.membersFarthestFromCenter(
                    availableMembers,
                    centerEmbedding: cluster.mergedEmbedding
                )
                return UnresolvedReviewGroup(
                    clusterID: cluster.id,
                    assignmentHeadIDs: Set(cluster.headIDs),
                    members: members,
                    representative: representative
                )
            }
        let headsByCharacterID = Dictionary(
            grouping: reviewHeads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: \.0
        )
        let registeredGroups: [CharacterReviewGroup] =
            input.characters.compactMap { character in
                guard let entries = headsByCharacterID[character.id],
                      !entries.isEmpty else { return nil }
                return CharacterReviewGroup(
                    character: character,
                    heads: entries.map(\.1)
                )
            }
        return AnalysisReviewSnapshot(
            cards: cards,
            reviewHeads: reviewHeads,
            unresolvedGroups: unresolvedGroups,
            registeredGroups: registeredGroups,
            unresolvedHeadCount: unresolvedHeadIDs.count
        )
    }
}
