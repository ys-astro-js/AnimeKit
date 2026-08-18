import Foundation

struct ClusterResult: Identifiable, Hashable, Sendable {
    let id: Int
    var label: String
    var headIDs: [UUID]
    var representativeHeadID: UUID
    var mergedEmbedding: [Float]
    var characterMatch: ClusterCharacterMatch? = nil
}

struct ClusterCharacterMatch: Hashable, Sendable {
    let characterID: UInt64
    let matchPercentage: Int
}

enum UnresolvedClustering {
    static let defaultPersistenceVersion = persistenceVersion(
        clusteringConfiguration: [
            "optics-xi",
            String(AppConstants.opticsMaxEpsilon),
            String(AppConstants.opticsMinimumSamples),
            String(AppConstants.opticsMinimumClusterSize),
            String(AppConstants.opticsXi),
        ].joined(separator: ":")
    )

    static func persistenceVersion(
        clusteringConfiguration: String
    ) -> String {
        [
            "v1",
            AppConstants.modelVersion,
            String(AppConstants.clusterMergedToCharacterMergedThreshold),
            clusteringConfiguration,
        ].joined(separator: ":")
    }

    static func candidates(in heads: [HeadDetection]) -> [HeadDetection] {
        heads.filter {
            $0.characterID == nil
                && $0.embedding.count == AppConstants.embeddingDimensions
        }
    }

    static func membersFarthestFromCenter(
        _ members: [HeadDetection],
        centerEmbedding: [Float]
    ) -> [HeadDetection] {
        members.enumerated()
            .map { offset, member in
                let distance: Float
                if !centerEmbedding.isEmpty,
                   member.embedding.count == centerEmbedding.count {
                    let candidate = VectorMath.embeddingDistance(
                        member.embedding,
                        centerEmbedding
                    )
                    distance = candidate.isFinite ? candidate : -.infinity
                } else {
                    distance = -.infinity
                }
                return (offset: offset, member: member, distance: distance)
            }
            .sorted { lhs, rhs in
                if lhs.distance != rhs.distance {
                    return lhs.distance > rhs.distance
                }
                return lhs.offset < rhs.offset
            }
            .map { $0.member }
    }

    static func characterMatch(
        for clusterEmbedding: [Float],
        among characters: [CharacterRecord]
    ) -> ClusterCharacterMatch? {
        guard clusterEmbedding.count == AppConstants.embeddingDimensions,
              VectorMath.l2Norm(clusterEmbedding) > .ulpOfOne else {
            return nil
        }

        let nearest = characters.compactMap {
            character -> (character: CharacterRecord, distance: Float)? in
            let embedding = character.mergedEmbedding
            guard embedding.count == clusterEmbedding.count,
                  VectorMath.l2Norm(embedding) > .ulpOfOne else {
                return nil
            }
            let distance = VectorMath.embeddingDistance(clusterEmbedding, embedding)
            guard distance.isFinite else { return nil }
            return (character, distance)
        }.min {
            if $0.distance != $1.distance {
                return $0.distance < $1.distance
            }
            return $0.character.id < $1.character.id
        }

        guard let nearest,
              nearest.distance
                <= AppConstants.clusterMergedToCharacterMergedThreshold else {
            return nil
        }
        return ClusterCharacterMatch(
            characterID: nearest.character.id,
            matchPercentage: VectorMath.matchPercentage(
                for: nearest.distance
            )
        )
    }

    static func cluster(
        mostOverlapping headIDs: Set<UUID>,
        in clusters: [ClusterResult]
    ) -> ClusterResult? {
        var bestMatch: (cluster: ClusterResult, overlapCount: Int)?
        for candidate in clusters {
            let overlapCount = headIDs.intersection(candidate.headIDs).count
            guard overlapCount > 0 else { continue }
            if let bestMatch, bestMatch.overlapCount >= overlapCount {
                continue
            }
            bestMatch = (candidate, overlapCount)
        }
        return bestMatch?.cluster
    }

    static func groupsByCharacterMatch(
        in clusters: [ClusterResult],
        manuallyGroupedHeadIDs: Set<UUID> = []
    ) -> [[ClusterResult]] {
        let matchedClusters = clusters.compactMap {
            cluster -> (characterID: UInt64, cluster: ClusterResult)? in
            guard manuallyGroupedHeadIDs.isDisjoint(with: cluster.headIDs) else {
                return nil
            }
            return cluster.characterMatch.map {
                (characterID: $0.characterID, cluster: cluster)
            }
        }
        let clustersByCharacterID = Dictionary(
            grouping: matchedClusters,
            by: \.characterID
        ).mapValues { $0.map(\.cluster) }
        var emittedCharacterIDs = Set<UInt64>()

        return clusters.compactMap { cluster -> [ClusterResult]? in
            guard manuallyGroupedHeadIDs.isDisjoint(with: cluster.headIDs) else {
                return [cluster]
            }
            guard let characterID = cluster.characterMatch?.characterID else {
                return [cluster]
            }
            guard emittedCharacterIDs.insert(characterID).inserted else {
                return nil
            }
            return clustersByCharacterID[characterID] ?? [cluster]
        }
    }

    static func suggestionsFirstBySimilarity(
        _ clusters: [ClusterResult]
    ) -> [ClusterResult] {
        let suggestions = clusters.filter { $0.characterMatch != nil }
        var remaining = clusters.filter { $0.characterMatch == nil }
        guard !remaining.isEmpty else { return suggestions }

        var ordered = [remaining.removeFirst()]
        ordered.reserveCapacity(remaining.count + 1)

        while let current = ordered.last, !remaining.isEmpty {
            var nearestIndex = remaining.startIndex
            var nearestDistance = clusterDistance(
                current,
                remaining[nearestIndex]
            )

            for index in remaining.indices.dropFirst() {
                let distance = clusterDistance(current, remaining[index])
                if distance < nearestDistance {
                    nearestIndex = index
                    nearestDistance = distance
                }
            }
            ordered.append(remaining.remove(at: nearestIndex))
        }

        return suggestions + ordered
    }

    private static func clusterDistance(
        _ lhs: ClusterResult,
        _ rhs: ClusterResult
    ) -> Float {
        guard lhs.mergedEmbedding.count == AppConstants.embeddingDimensions,
              rhs.mergedEmbedding.count == AppConstants.embeddingDimensions else {
            return .infinity
        }
        let distance = VectorMath.embeddingDistance(
            lhs.mergedEmbedding,
            rhs.mergedEmbedding
        )
        return distance.isFinite ? distance : .infinity
    }
}
