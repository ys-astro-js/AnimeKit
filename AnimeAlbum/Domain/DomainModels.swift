import CoreGraphics
import Foundation

enum AppConstants {
    static let analysisMaxPixelDimension: CGFloat = 2_048
    static let embeddingDimensions = 768
    static let detectorConfidence: Float = 0.368
    static let detectorIoU: Float = 0.7
    static let headPaddingRatio: CGFloat = 0.10
    static let ccipThreshold: Float = 0.17847511429108218
    static let opticsMaxEpsilon: Float = 0.1836453739562513
    static let opticsMinimumSamples = 5
    static let nearestCandidateCount = 5
    static let detectorRevision = "06604feee81983792a57c21081e539c0ae229833"
    static let ccipRevision = "eb2acdd29af1703388d3d0c04221add322bc9110"
    static let ccipModel = "ccip-caformer-24-randaug-pruned"
    static let ccipModelVersion = "\(ccipRevision)/\(ccipModel)"
    static let preprocessingVersion = "rgb-top-left-v2"
    static let modelVersion = "\(detectorRevision):\(ccipModelVersion):\(preprocessingVersion)"
}

struct DistanceMatrix: Sendable {
    let dimension: Int
    private let values: [Float]

    init(dimension: Int, values: [Float]) {
        precondition(dimension >= 0)
        precondition(values.count == dimension * dimension)
        self.dimension = dimension
        self.values = values
    }

    init(_ rows: [[Float]]) {
        let dimension = rows.count
        precondition(rows.allSatisfy { $0.count == dimension })
        self.init(dimension: dimension, values: rows.flatMap { $0 })
    }

    subscript(row: Int, column: Int) -> Float {
        values[row * dimension + column]
    }

    func row(_ row: Int) -> ArraySlice<Float> {
        let start = row * dimension
        return values[start..<(start + dimension)]
    }
}

enum ProcessingState: Int, Codable, Sendable {
    case pending
    case processing
    case processed
    case skippedCloudOnly
    case failed
}

struct PhotoAssetRecord: Identifiable, Hashable, Sendable {
    let id: String
    let creationDate: Date?
    let modificationDate: Date?
    var state: ProcessingState
    var errorMessage: String?

    init(
        id: String,
        creationDate: Date? = nil,
        modificationDate: Date?,
        state: ProcessingState,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.state = state
        self.errorMessage = errorMessage
    }
}

struct PhotoAssetDetails: Identifiable, Hashable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let pixelWidth: Int
    let pixelHeight: Int
    let format: String
    let creationDate: Date?

    var pixelCount: Int {
        pixelWidth * pixelHeight
    }
}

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

struct PhotoSyncCursor: Equatable, Sendable {
    var creationDate: Date
    var processedIdentifiersAtDate: Set<String>

    func advanced(through assets: [PhotoAssetRecord]) -> PhotoSyncCursor? {
        guard let lastDate = assets.compactMap(\.creationDate).max() else {
            return nil
        }
        let identifiersAtLastDate = Set(
            assets.compactMap { asset in
                asset.creationDate == lastDate ? asset.id : nil
            }
        )
        return PhotoSyncCursor(
            creationDate: lastDate,
            processedIdentifiersAtDate: lastDate == creationDate
                ? processedIdentifiersAtDate.union(identifiersAtLastDate)
                : identifiersAtLastDate
        )
    }
}

struct NormalizedBox: Codable, Hashable, Sendable {
    var minX: Float
    var minY: Float
    var maxX: Float
    var maxY: Float

    var cgRect: CGRect {
        CGRect(x: CGFloat(minX), y: CGFloat(minY), width: CGFloat(maxX - minX), height: CGFloat(maxY - minY))
    }

    func padded(by ratio: CGFloat) -> NormalizedBox {
        let width = CGFloat(maxX - minX)
        let height = CGFloat(maxY - minY)
        return NormalizedBox(
            minX: Float(max(0, CGFloat(minX) - width * ratio)),
            minY: Float(max(0, CGFloat(minY) - height * ratio)),
            maxX: Float(min(1, CGFloat(maxX) + width * ratio)),
            maxY: Float(min(1, CGFloat(maxY) + height * ratio))
        )
    }
}

enum ImageGeometry {
    static func aspectFitRect(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else { return .zero }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let fittedSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (containerSize.width - fittedSize.width) / 2,
            y: (containerSize.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }

    static func displayedRect(for box: NormalizedBox, imageSize: CGSize, containerSize: CGSize) -> CGRect {
        let imageRect = aspectFitRect(imageSize: imageSize, containerSize: containerSize)
        return CGRect(
            x: imageRect.minX + CGFloat(box.minX) * imageRect.width,
            y: imageRect.minY + CGFloat(box.minY) * imageRect.height,
            width: CGFloat(box.maxX - box.minX) * imageRect.width,
            height: CGFloat(box.maxY - box.minY) * imageRect.height
        ).intersection(CGRect(origin: .zero, size: containerSize))
    }
}

struct HeadDetection: Identifiable, Hashable, Sendable {
    let id: UUID
    let assetIdentifier: String
    let box: NormalizedBox
    let confidence: Float
    var embedding: [Float]
    var characterID: UInt64?
    var unresolvedGroupID: UUID? = nil
}

struct CharacterAlbumAsset: Identifiable, Hashable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let sourceHeadID: UUID

    init?(
        assetIdentifier: String,
        heads: [HeadDetection]
    ) {
        guard let sourceHeadID = heads.first?.id else { return nil }
        self.assetIdentifier = assetIdentifier
        self.heads = heads
        self.sourceHeadID = sourceHeadID
    }

    static func groupedPreservingOrder(
        from heads: [HeadDetection]
    ) -> [Self] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]
        for head in heads {
            if headsByAsset[head.assetIdentifier] == nil {
                assetOrder.append(head.assetIdentifier)
            }
            headsByAsset[head.assetIdentifier, default: []].append(head)
        }
        return assetOrder.compactMap { assetIdentifier in
            headsByAsset[assetIdentifier].flatMap {
                Self(assetIdentifier: assetIdentifier, heads: $0)
            }
        }
    }
}

struct CharacterRecord: Identifiable, Hashable, Sendable {
    var id: UInt64
    var label: String
    var representativeAssetIdentifier: String
    var representativeHeadID: UUID
    var mergedEmbedding: [Float]
    var albumIdentifier: String?
    var memberHeadIDs: [UUID]

    static func normalizedLabel(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func hasDuplicateLabel(
        _ label: String,
        among characters: [Self],
        excluding excludedID: UInt64? = nil
    ) -> Bool {
        matchingLabel(
            label,
            among: characters,
            excluding: excludedID
        ) != nil
    }

    static func matchingLabel(
        _ label: String,
        among characters: [Self],
        excluding excludedID: UInt64? = nil
    ) -> Self? {
        characters.first {
            $0.id != excludedID
                && $0.label.compare(
                    label,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) == .orderedSame
        }
    }
}

enum CharacterListSortOrder: String, CaseIterable, Identifiable, Sendable {
    case similarity
    case alphabetical

    var id: Self { self }

    var title: String {
        switch self {
        case .alphabetical: "가나다순"
        case .similarity: "유사도순"
        }
    }
}

struct CharacterListRanking: Identifiable, Sendable {
    var id: UInt64 { character.id }
    let character: CharacterRecord
    let matchPercentage: Int?
}

struct CharacterRankingTaskID: Hashable, Sendable {
    let dataRevision: Int
    let sortOrder: CharacterListSortOrder
}

enum CharacterListSorter {
    static func rankings(
        _ characters: [CharacterRecord],
        by order: CharacterListSortOrder,
        referenceEmbedding: [Float]
    ) -> [CharacterListRanking] {
        let distancesByCharacterID = Dictionary(
            uniqueKeysWithValues: characters.compactMap {
                character -> (UInt64, Float)? in
                guard let distance = distance(
                    from: referenceEmbedding,
                    to: character.mergedEmbedding
                ) else { return nil }
                return (character.id, distance)
            }
        )
        let sortedCharacters: [CharacterRecord]
        switch order {
        case .alphabetical:
            sortedCharacters = characters.sorted(by: areInAlphabeticalOrder)
        case .similarity:
            guard referenceEmbedding.count == AppConstants.embeddingDimensions else {
                sortedCharacters = characters.sorted(by: areInAlphabeticalOrder)
                break
            }
            sortedCharacters = characters.sorted { lhs, rhs in
                let lhsDistance = distancesByCharacterID[lhs.id]
                let rhsDistance = distancesByCharacterID[rhs.id]
                switch (lhsDistance, rhsDistance) {
                case let (lhsDistance?, rhsDistance?) where lhsDistance != rhsDistance:
                    return lhsDistance < rhsDistance
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return areInAlphabeticalOrder(lhs, rhs)
                }
            }
        }
        return sortedCharacters.map { character in
            CharacterListRanking(
                character: character,
                matchPercentage: distancesByCharacterID[character.id].map {
                    VectorMath.ccipMatchPercentage(for: $0)
                }
            )
        }
    }

    static func sorted(
        _ characters: [CharacterRecord],
        by order: CharacterListSortOrder,
        referenceEmbedding: [Float]
    ) -> [CharacterRecord] {
        rankings(
            characters,
            by: order,
            referenceEmbedding: referenceEmbedding
        ).map(\.character)
    }

    static func referenceEmbedding(for heads: [HeadDetection]) -> [Float] {
        let embeddings = heads
            .map(\.embedding)
            .filter { $0.count == AppConstants.embeddingDimensions }
        return VectorMath.mergeCCIP(embeddings)
    }

    static func rankings(
        _ characters: [CharacterRecord],
        by order: CharacterListSortOrder,
        referenceHeads: [HeadDetection]
    ) async -> [CharacterListRanking] {
        await Task.detached(priority: .userInitiated) {
            rankings(
                characters,
                by: order,
                referenceEmbedding: referenceEmbedding(for: referenceHeads)
            )
        }.value
    }

    static func matchPercentage(
        referenceEmbedding: [Float],
        candidateEmbedding: [Float]
    ) -> Int? {
        guard let distance = distance(
            from: referenceEmbedding,
            to: candidateEmbedding
        ) else { return nil }
        return VectorMath.ccipMatchPercentage(for: distance)
    }

    private static func distance(
        from referenceEmbedding: [Float],
        to candidateEmbedding: [Float]
    ) -> Float? {
        guard referenceEmbedding.count == AppConstants.embeddingDimensions,
              candidateEmbedding.count == referenceEmbedding.count,
              VectorMath.l2Norm(referenceEmbedding) > .ulpOfOne,
              VectorMath.l2Norm(candidateEmbedding) > .ulpOfOne else {
            return nil
        }
        let distance = VectorMath.ccipDistance(
            referenceEmbedding,
            candidateEmbedding
        )
        return distance.isFinite ? distance : nil
    }

    private static func areInAlphabeticalOrder(
        _ lhs: CharacterRecord,
        _ rhs: CharacterRecord
    ) -> Bool {
        let comparison = lhs.label.localizedStandardCompare(rhs.label)
        if comparison == .orderedSame {
            return lhs.id < rhs.id
        }
        return comparison == .orderedAscending
    }
}

struct AnalysisProgress: Equatable, Sendable {
    var total = 0
    var processed = 0
    var skipped = 0
    var failed = 0
    var currentAssetIdentifier: String?

    var completedCount: Int {
        processed + skipped + failed
    }

    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(completedCount) / Double(total)
    }
}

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
    static func candidates(in heads: [HeadDetection]) -> [HeadDetection] {
        heads.filter {
            $0.characterID == nil
                && $0.embedding.count == AppConstants.embeddingDimensions
        }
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
            let distance = VectorMath.ccipDistance(
                clusterEmbedding,
                embedding
            )
            guard distance.isFinite else { return nil }
            return (character, distance)
        }.min {
            if $0.distance != $1.distance {
                return $0.distance < $1.distance
            }
            return $0.character.id < $1.character.id
        }

        guard let nearest,
              nearest.distance <= AppConstants.ccipThreshold else {
            return nil
        }
        return ClusterCharacterMatch(
            characterID: nearest.character.id,
            matchPercentage: VectorMath.ccipMatchPercentage(
                for: nearest.distance
            )
        )
    }

    static func groupsByCharacterMatch(
        in clusters: [ClusterResult],
        manuallyGroupedHeadIDs: Set<UUID> = []
    ) -> [[ClusterResult]] {
        let matchedClusters = clusters.compactMap {
            cluster -> (characterID: UInt64, cluster: ClusterResult)? in
            guard manuallyGroupedHeadIDs.isDisjoint(
                with: cluster.headIDs
            ) else {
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
            guard manuallyGroupedHeadIDs.isDisjoint(
                with: cluster.headIDs
            ) else {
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
              rhs.mergedEmbedding.count == AppConstants.embeddingDimensions
        else {
            return .infinity
        }
        let distance = VectorMath.ccipDistance(
            lhs.mergedEmbedding,
            rhs.mergedEmbedding
        )
        return distance.isFinite ? distance : .infinity
    }
}

enum PhotoLibraryAccess: Equatable, Sendable {
    case notDetermined
    case full
    case limited
    case denied
}

struct PersistenceSnapshot: Sendable {
    let characters: [CharacterRecord]
    let heads: [HeadDetection]
    let photos: [PhotoAssetRecord]
    let duplicateImageGroups: [DuplicateImageGroup]
}

struct PhotoAnalysisUpdate: Sendable {
    let photo: PhotoAssetRecord
    let heads: [HeadDetection]
}

enum AnalysisError: LocalizedError {
    case fullPhotoAccessRequired
    case neuralEngineUnavailable
    case neuralEngineModelUnavailable(String, String)
    case modelResourceMissing(String)
    case invalidModelOutput(String)
    case invalidEmbeddingDimension(Int)
    case imageUnavailable
    case noHeadsDetected

    var errorDescription: String? {
        switch self {
        case .fullPhotoAccessRequired: "전체 사진 접근 권한이 필요합니다."
        case .neuralEngineUnavailable:
            "Apple Neural Engine을 사용할 수 있는 실제 기기가 필요합니다. 시뮬레이터와 CPU 전용 실행은 지원하지 않습니다."
        case .neuralEngineModelUnavailable(let name, let reason):
            "\(name)을 Neural Engine용 단일 Core ML MLProgram으로 로드하지 못했습니다. CPU fallback은 비활성화되어 있습니다: \(reason)"
        case .modelResourceMissing(let name): "번들 모델을 찾을 수 없습니다: \(name)"
        case .invalidModelOutput(let message): "모델 출력이 올바르지 않습니다: \(message)"
        case .invalidEmbeddingDimension(let count): "사진 특징 정보를 읽을 수 없습니다: \(count)"
        case .imageUnavailable: "기기에 저장된 원본 이미지를 가져올 수 없습니다."
        case .noHeadsDetected: "캐릭터가 감지되지 않았습니다."
        }
    }
}
