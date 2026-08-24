import Foundation

struct CharacterAlbumAsset: Identifiable, Hashable, Sendable {
    var id: String { assetIdentifier }
    var sourceHead: HeadDetection { heads[0] }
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

enum CharacterMatchPurpose: Sendable {
    case head
    case cluster
}

struct CharacterConfidenceMatch: Sendable {
    let character: CharacterRecord
    let cosineSimilarity: Float
    let verifierScore: Double

    var distance: Float {
        (1 - cosineSimilarity) / 2
    }
}

enum CharacterConfidenceVerifier {
    static let policyVersion =
        "phase2-practical-top1-nac/1ee705bc0498b7c328a4ab1965bdfcdcfc0706756d965446f6e9a6e00f502b57"
    static let confidenceCandidateCount = 32

    private struct Policy {
        let threshold: Double
        let coefficients: [Double]
        let means: [Double]
        let scales: [Double]
    }

    private struct RankedCandidate {
        let character: CharacterRecord
        let similarity: Float
    }

    static func threshold(for purpose: CharacterMatchPurpose) -> Double {
        policy(for: purpose).threshold
    }

    static func match(
        queryEmbedding: [Float],
        querySupport: Int,
        among characters: [CharacterRecord],
        purpose: CharacterMatchPurpose
    ) -> CharacterConfidenceMatch? {
        guard queryEmbedding.count == AppConstants.embeddingDimensions,
              queryEmbedding.allSatisfy(\.isFinite),
              VectorMath.l2Norm(queryEmbedding) > .ulpOfOne else {
            return nil
        }

        let validCharacters = characters.filter {
            $0.mergedEmbedding.count == queryEmbedding.count
                && $0.mergedEmbedding.allSatisfy(\.isFinite)
                && VectorMath.l2Norm($0.mergedEmbedding) > .ulpOfOne
        }
        let similarities = VectorMath.cosineSimilarities(
            query: queryEmbedding,
            candidates: validCharacters.map(\.mergedEmbedding)
        )
        let ranked = zip(validCharacters, similarities)
            .map { character, similarity in
                RankedCandidate(
                    character: character,
                    similarity: similarity
                )
            }
            .sorted { lhs, rhs in
                if lhs.similarity != rhs.similarity {
                    return lhs.similarity > rhs.similarity
                }
                return lhs.character.id < rhs.character.id
            }
        guard let topCandidate = ranked.first else { return nil }

        let confidenceSimilarities = ranked.prefix(confidenceCandidateCount)
            .map { Double($0.similarity) }
        let score = confidenceScore(
            similarities: confidenceSimilarities,
            gallerySize: ranked.count,
            gallerySupport: topCandidate.character.memberHeadIDs.count,
            querySupport: querySupport,
            purpose: purpose
        )
        guard score > threshold(for: purpose) else { return nil }

        return CharacterConfidenceMatch(
            character: topCandidate.character,
            cosineSimilarity: topCandidate.similarity,
            verifierScore: score
        )
    }

    static func confidenceScore(
        similarities: [Double],
        gallerySize: Int,
        gallerySupport: Int,
        querySupport: Int,
        purpose: CharacterMatchPurpose
    ) -> Double {
        precondition(!similarities.isEmpty)
        precondition(similarities.count <= confidenceCandidateCount)

        let top1 = similarities[0]
        let hasCompetitor = similarities.count > 1
        let top1MinusTop2: Double
        let top1MinusOtherMean: Double
        let nacLogOdds: Double
        if hasCompetitor {
            let others = similarities.dropFirst()
            top1MinusTop2 = top1 - others[others.startIndex]
            top1MinusOtherMean = top1
                - others.reduce(0, +) / Double(others.count)
            let maximumOther = others.max()!
            let logSumExponential = maximumOther + log(
                others.reduce(0) {
                    $0 + exp($1 - maximumOther)
                }
            )
            nacLogOdds = top1 - logSumExponential
        } else {
            top1MinusTop2 = 0
            top1MinusOtherMean = 0
            nacLogOdds = 0
        }

        let clampedGallerySize = min(max(gallerySize, 1), 4_340)
        let clampedGallerySupport = min(max(gallerySupport, 1), 4)
        let clampedQuerySupport = min(max(querySupport, 1), 8)
        let features = [
            top1,
            top1MinusTop2,
            top1MinusOtherMean,
            nacLogOdds,
            log1p(Double(clampedGallerySize)),
            log2(Double(clampedGallerySupport)),
            log2(Double(clampedQuerySupport)),
            hasCompetitor ? 1.0 : 0.0,
        ]
        let policy = policy(for: purpose)
        precondition(
            policy.coefficients.count == features.count
                && policy.means.count == features.count
                && policy.scales.count == features.count
        )
        return features.indices.reduce(0) { score, index in
            score + policy.coefficients[index]
                * (features[index] - policy.means[index])
                / policy.scales[index]
        }
    }

    private static func policy(for purpose: CharacterMatchPurpose) -> Policy {
        switch purpose {
        case .head:
            Policy(
                threshold: 0.12215048439741145,
                coefficients: [
                    0.8100432690713832,
                    0.3771308756625542,
                    0.14108057902703042,
                    0.03249948293091002,
                    -0.04999420471047544,
                    -0.12663316511579165,
                    0,
                    -0.4026249863991139,
                ],
                means: [
                    0.48714070827221023,
                    0.14354546729259512,
                    0.2831754203548948,
                    -2.2258971876708475,
                    4.172845908418326,
                    1.0000000000058158,
                    0,
                    0.8571428571652695,
                ],
                scales: [
                    0.21763559005134392,
                    0.16931295598043283,
                    0.20648865236996672,
                    1.2405125178587848,
                    2.558462569558219,
                    0.8164965809229826,
                    0.000001,
                    0.3499271061050613,
                ]
            )
        case .cluster:
            Policy(
                threshold: 0.15651868972502717,
                coefficients: [
                    0.745143578989917,
                    0.5034147394057235,
                    0.026308556206706194,
                    -0.0020287123105213797,
                    -0.016838744458920786,
                    -0.13176552947607376,
                    -0.15400159115660908,
                    -0.38636278661901974,
                ],
                means: [
                    0.5457192061101624,
                    0.1687022375527583,
                    0.3219026856026218,
                    -2.1876870918675277,
                    4.172845908531112,
                    1.000000000010788,
                    1.5000000000055491,
                    0.8571428571583685,
                ],
                scales: [
                    0.24480568980379183,
                    0.19565837631842564,
                    0.23461822267573218,
                    1.236236596177854,
                    2.558462569558815,
                    0.8164965809317815,
                    1.1180339887335795,
                    0.34992710611378125,
                ]
            )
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
        embeddingModelVersion = AppConstants.embeddingModelVersion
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
        guard embeddingModelVersion == AppConstants.embeddingModelVersion else {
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
                    VectorMath.matchPercentage(for: $0)
                }
            )
        }
    }

    static func referenceEmbedding(for heads: [HeadDetection]) -> [Float] {
        let embeddings = heads
            .map(\.embedding)
            .filter { $0.count == AppConstants.embeddingDimensions }
        return VectorMath.mergedEmbedding(embeddings)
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
        let distance = VectorMath.embeddingDistance(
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
