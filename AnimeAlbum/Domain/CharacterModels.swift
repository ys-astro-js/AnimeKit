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

    static func labelsMatch(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(
            rhs,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) == .orderedSame
    }

    static func matchingLabel(
        _ label: String,
        among characters: [Self],
        excluding excludedID: UInt64? = nil
    ) -> Self? {
        characters.first {
            $0.id != excludedID
                && labelsMatch($0.label, label)
        }
    }
}

enum CharacterDataImportMode: Sendable {
    case merge
    case replace
}

struct CharacterDataArchive: Codable, Sendable {
    static let expectedTypeIdentifier =
        "com.stratocanvas.animekit.character-data"
    static let filenameExtension = "animecharacters"
    static let currentFormatVersion = 1

    struct Character: Codable, Sendable {
        let name: String
        let mergedEmbedding: [Float]
    }

    let typeIdentifier: String
    let formatVersion: Int
    let embeddingModelVersion: String
    let characters: [Character]

    init(characters: [CharacterRecord]) {
        typeIdentifier = Self.expectedTypeIdentifier
        formatVersion = Self.currentFormatVersion
        embeddingModelVersion = AppConstants.ccipModelVersion
        self.characters = characters
            .sorted {
                $0.label.localizedStandardCompare($1.label)
                    == .orderedAscending
            }
            .map {
                Character(
                    name: $0.label,
                    mergedEmbedding: $0.mergedEmbedding
                )
            }
    }

    init(
        typeIdentifier: String = CharacterDataArchive.expectedTypeIdentifier,
        formatVersion: Int,
        embeddingModelVersion: String,
        characters: [Character]
    ) {
        self.typeIdentifier = typeIdentifier
        self.formatVersion = formatVersion
        self.embeddingModelVersion = embeddingModelVersion
        self.characters = characters
    }

    func characterRecords() throws -> [CharacterRecord] {
        guard typeIdentifier == Self.expectedTypeIdentifier else {
            throw CharacterDataArchiveError.invalidTypeIdentifier
        }
        guard formatVersion == Self.currentFormatVersion else {
            throw CharacterDataArchiveError.unsupportedFormatVersion(
                formatVersion
            )
        }
        guard embeddingModelVersion == AppConstants.ccipModelVersion else {
            throw CharacterDataArchiveError.incompatibleEmbeddingModel
        }

        var records: [CharacterRecord] = []
        records.reserveCapacity(characters.count)
        for character in characters {
            let name = CharacterRecord.normalizedLabel(character.name)
            guard !name.isEmpty else {
                throw CharacterDataArchiveError.emptyCharacterName
            }
            guard !CharacterRecord.hasDuplicateLabel(name, among: records)
            else {
                throw CharacterDataArchiveError.duplicateCharacterName(name)
            }
            guard character.mergedEmbedding.count
                    == AppConstants.embeddingDimensions else {
                throw CharacterDataArchiveError.invalidEmbeddingDimension(
                    name,
                    character.mergedEmbedding.count
                )
            }
            guard character.mergedEmbedding.allSatisfy(\.isFinite) else {
                throw CharacterDataArchiveError.invalidEmbeddingValue(name)
            }
            records.append(
                CharacterRecord(
                    id: 0,
                    label: name,
                    representativeAssetIdentifier: "",
                    representativeHeadID: UUID(),
                    mergedEmbedding: character.mergedEmbedding,
                    albumIdentifier: nil,
                    memberHeadIDs: []
                )
            )
        }
        return records
    }
}

enum CharacterDataArchiveError: LocalizedError {
    case invalidTypeIdentifier
    case unsupportedFormatVersion(Int)
    case incompatibleEmbeddingModel
    case emptyCharacterName
    case duplicateCharacterName(String)
    case invalidEmbeddingDimension(String, Int)
    case invalidEmbeddingValue(String)

    var errorDescription: String? {
        switch self {
        case .invalidTypeIdentifier:
            "AnimeKit 캐릭터 데이터 파일이 아닙니다."
        case .unsupportedFormatVersion:
            "지원하지 않는 캐릭터 데이터 파일입니다."
        case .incompatibleEmbeddingModel:
            "현재 버전과 호환되지 않는 캐릭터 식별 정보입니다."
        case .emptyCharacterName:
            "이름이 없는 캐릭터가 포함되어 있습니다."
        case .duplicateCharacterName(let name):
            "중복된 캐릭터 이름이 포함되어 있습니다: \(name)"
        case .invalidEmbeddingDimension(let name, let count):
            "\(name)의 캐릭터 식별 정보 크기가 올바르지 않습니다: \(count)"
        case .invalidEmbeddingValue(let name):
            "\(name)의 캐릭터 식별 정보가 올바르지 않습니다."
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
