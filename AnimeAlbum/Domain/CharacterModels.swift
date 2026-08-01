import Foundation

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
        matchingLabel(label, among: characters, excluding: excludedID) != nil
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
