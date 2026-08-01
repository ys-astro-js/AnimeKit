import Foundation

struct DuplicateEmbeddingGroup: Identifiable, Hashable, Sendable {
    var id: String {
        assetIdentifiers.joined(separator: "|")
    }

    let assetIdentifiers: [String]
    let minimumSimilarity: Float

    var minimumMatchPercentage: Int {
        VectorMath.ccipMatchPercentage(
            forSimilarity: minimumSimilarity
        )
    }
}

struct DuplicateImageGroup: Identifiable, Hashable, Sendable {
    var id: String {
        assets.map(\.assetIdentifier).joined(separator: "|")
    }

    let assets: [PhotoAssetDetails]
    let minimumSimilarity: Float

    var minimumMatchPercentage: Int {
        VectorMath.ccipMatchPercentage(
            forSimilarity: minimumSimilarity
        )
    }

    var recommendedKeeperIdentifier: String? {
        assets.max { lhs, rhs in
            if lhs.pixelCount != rhs.pixelCount {
                return lhs.pixelCount < rhs.pixelCount
            }
            switch (lhs.creationDate, rhs.creationDate) {
            case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
                return lhsDate > rhsDate
            case (nil, _?):
                return true
            case (_?, nil):
                return false
            default:
                return lhs.assetIdentifier > rhs.assetIdentifier
            }
        }?.assetIdentifier
    }
}

struct DuplicateImageScanSummary: Sendable {
    let groups: [DuplicateImageGroup]
}

enum DuplicateImageDetector {
    static let matchPercentageThreshold = 98
    static let maximumAspectRatioDifference = 0.005
    static let persistenceVersion = [
        "1",
        AppConstants.modelVersion,
        String(matchPercentageThreshold),
        String(maximumAspectRatioDifference),
    ].joined(separator: ":")

    static func groups(
        in heads: [HeadDetection],
        assetDetails: [PhotoAssetDetails] = [],
        minimumMatchPercentage: Int = matchPercentageThreshold
    ) -> [DuplicateEmbeddingGroup] {
        let detailsByIdentifier = Dictionary(
            uniqueKeysWithValues: assetDetails.map {
                ($0.assetIdentifier, $0)
            }
        )
        let embeddingsByAsset = Dictionary(grouping: heads, by: \.assetIdentifier)
            .compactMapValues { assetHeads -> [Float]? in
                let embeddings = assetHeads
                    .map(\.embedding)
                    .filter {
                        $0.count == AppConstants.embeddingDimensions
                            && VectorMath.l2Norm($0) > .ulpOfOne
                    }
                guard !embeddings.isEmpty else { return nil }
                return VectorMath.mergeCCIP(embeddings)
            }
        let photos = embeddingsByAsset
            .map { PhotoEmbedding(assetIdentifier: $0.key, embedding: $0.value) }
            .sorted { $0.assetIdentifier < $1.assetIdentifier }
        var clusters: [[PhotoEmbedding]] = []

        for photo in photos {
            let matchingCluster = clusters.indices
                .compactMap { index -> (index: Int, average: Float)? in
                    let similarities = clusters[index].map {
                        similarity(photo.embedding, $0.embedding)
                    }
                    guard similarities.allSatisfy({
                        VectorMath.ccipMatchPercentage(for: 1 - $0)
                            >= minimumMatchPercentage
                    }),
                    clusters[index].allSatisfy({
                        hasMatchingAspectRatio(
                            photo.assetIdentifier,
                            $0.assetIdentifier,
                            detailsByIdentifier: detailsByIdentifier
                        )
                    }) else {
                        return nil
                    }
                    return (
                        index,
                        similarities.reduce(0, +) / Float(similarities.count)
                    )
                }
                .max { lhs, rhs in lhs.average < rhs.average }?
                .index

            if let matchingCluster {
                clusters[matchingCluster].append(photo)
            } else {
                clusters.append([photo])
            }
        }

        return clusters.compactMap { cluster in
            guard cluster.count > 1 else { return nil }
            let pairSimilarities = cluster.indices.flatMap { lhsIndex in
                cluster.indices.compactMap { rhsIndex -> Float? in
                    guard rhsIndex > lhsIndex else { return nil }
                    return similarity(
                        cluster[lhsIndex].embedding,
                        cluster[rhsIndex].embedding
                    )
                }
            }
            guard let minimumSimilarity = pairSimilarities.min() else {
                return nil
            }
            return DuplicateEmbeddingGroup(
                assetIdentifiers: cluster.map(\.assetIdentifier),
                minimumSimilarity: minimumSimilarity
            )
        }
        .sorted {
            if $0.assetIdentifiers.count != $1.assetIdentifiers.count {
                return $0.assetIdentifiers.count > $1.assetIdentifiers.count
            }
            return $0.id < $1.id
        }
    }

    private static func similarity(_ lhs: [Float], _ rhs: [Float]) -> Float {
        1 - VectorMath.ccipDistance(lhs, rhs)
    }

    private static func hasMatchingAspectRatio(
        _ lhsIdentifier: String,
        _ rhsIdentifier: String,
        detailsByIdentifier: [String: PhotoAssetDetails]
    ) -> Bool {
        guard !detailsByIdentifier.isEmpty else { return true }
        guard let lhs = detailsByIdentifier[lhsIdentifier],
              let rhs = detailsByIdentifier[rhsIdentifier],
              lhs.pixelWidth > 0,
              lhs.pixelHeight > 0,
              rhs.pixelWidth > 0,
              rhs.pixelHeight > 0 else {
            return false
        }
        let lhsCrossProduct = Double(lhs.pixelWidth) * Double(rhs.pixelHeight)
        let rhsCrossProduct = Double(rhs.pixelWidth) * Double(lhs.pixelHeight)
        let denominator = max(lhsCrossProduct, rhsCrossProduct)
        guard denominator > 0 else { return false }
        return abs(lhsCrossProduct - rhsCrossProduct) / denominator
            <= maximumAspectRatioDifference
    }

    private struct PhotoEmbedding {
        let assetIdentifier: String
        let embedding: [Float]
    }
}
