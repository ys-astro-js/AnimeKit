import Foundation

struct DuplicateHashGroup: Identifiable, Hashable, Sendable {
    var id: String {
        assetIdentifiers.joined(separator: "|")
    }

    let assetIdentifiers: [String]
    let minimumSimilarity: Float

    var minimumMatchPercentage: Int {
        Int((minimumSimilarity * 100).rounded())
    }
}

struct DuplicateImageGroup: Identifiable, Hashable, Sendable {
    var id: String {
        assets.map(\.assetIdentifier).joined(separator: "|")
    }

    let assets: [PhotoAssetDetails]
    let minimumSimilarity: Float

    var minimumMatchPercentage: Int {
        Int((minimumSimilarity * 100).rounded())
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
    let benchmark: DuplicateImageScanBenchmark
}

struct DuplicateImageScanBenchmark: Equatable, Sendable {
    let imageCount: Int
    let preparationSeconds: TimeInterval
    let imageLoadingSeconds: TimeInterval
    let hashingSeconds: TimeInterval
    let comparisonSeconds: TimeInterval
    let totalSeconds: TimeInterval

    var otherSeconds: TimeInterval {
        max(
            0,
            totalSeconds
                - preparationSeconds
                - imageLoadingSeconds
                - hashingSeconds
                - comparisonSeconds
        )
    }

    var imagesPerSecond: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(imageCount) / totalSeconds
    }
}

enum DuplicateImageDetector {
    /// Meta's recommended starting thresholds: match at Hamming distance <= 31
    /// and discard hashes whose quality is <= 49.
    static let maximumHammingDistance = 31
    static let minimumQuality = 50
    static let hashPersistenceVersion = [
        "pdq",
        "256",
        "rgba8-srgb-orientation-up-max512-v2",
    ].joined(separator: ":")
    static let persistenceVersion = [
        "pdq",
        "256",
        String(maximumHammingDistance),
        String(minimumQuality),
        "rgba8-srgb-orientation-up-max512-v2",
    ].joined(separator: ":")

    static func groups(
        in photoHashes: [PDQPhotoHash],
        maximumHammingDistance: Int = maximumHammingDistance,
        minimumQuality: Int = minimumQuality
    ) -> [DuplicateHashGroup] {
        let photos = photoHashes
            .filter { $0.quality >= minimumQuality }
            .sorted { $0.assetIdentifier < $1.assetIdentifier }
        var clusters: [[PDQPhotoHash]] = []

        for photo in photos {
            let matchingCluster = clusters.indices.compactMap {
                index -> (index: Int, averageDistance: Double)? in
                    let distances = clusters[index].map {
                        photo.hash.hammingDistance(to: $0.hash)
                    }
                    guard distances.allSatisfy({
                        $0 <= maximumHammingDistance
                    }) else {
                        return nil
                    }
                    return (
                        index,
                        Double(distances.reduce(0, +))
                            / Double(distances.count)
                    )
                }
                .min {
                    if $0.averageDistance != $1.averageDistance {
                        return $0.averageDistance < $1.averageDistance
                    }
                    return $0.index < $1.index
                }?
                .index

            if let matchingCluster {
                clusters[matchingCluster].append(photo)
            } else {
                clusters.append([photo])
            }
        }

        return clusters.compactMap { cluster in
            guard cluster.count > 1 else { return nil }
            let pairDistances = cluster.indices.flatMap { lhsIndex in
                cluster.indices.compactMap { rhsIndex -> Int? in
                    guard rhsIndex > lhsIndex else { return nil }
                    return cluster[lhsIndex].hash.hammingDistance(
                        to: cluster[rhsIndex].hash
                    )
                }
            }
            guard let maximumDistance = pairDistances.max() else {
                return nil
            }
            return DuplicateHashGroup(
                assetIdentifiers: cluster.map(\.assetIdentifier),
                minimumSimilarity: 1
                    - Float(maximumDistance) / Float(PDQHash.bitCount)
            )
        }
        .sorted {
            if $0.assetIdentifiers.count != $1.assetIdentifiers.count {
                return $0.assetIdentifiers.count > $1.assetIdentifiers.count
            }
            return $0.id < $1.id
        }
    }
}

struct PDQPhotoHash: Hashable, Sendable {
    let assetIdentifier: String
    let hash: PDQHash
    let quality: Int
}

struct PDQPhotoHashRecord: Hashable, Sendable {
    let photoHash: PDQPhotoHash
    let sourceModificationDate: Date?
}
