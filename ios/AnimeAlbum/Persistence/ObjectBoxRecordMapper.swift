import Foundation

enum ObjectBoxRecordMapper {
    static func character(
        _ entity: CharacterEntity,
        heads: [DetectedHeadEntity]
    ) throws -> CharacterRecord {
        guard let uuid = UUID(uuidString: entity.representativeHeadUUID) else {
            throw AnalysisError.invalidModelOutput("대표 캐릭터 식별자")
        }
        return CharacterRecord(
            id: entity.id,
            label: entity.label,
            representativeAssetIdentifier: entity.representativeAssetIdentifier,
            representativeHeadID: uuid,
            mergedEmbedding: entity.mergedEmbedding ?? [],
            albumIdentifier: entity.albumIdentifier,
            memberHeadIDs: heads.compactMap { UUID(uuidString: $0.uuid) }
        )
    }

    static func head(_ entity: DetectedHeadEntity) -> HeadDetection? {
        guard let uuid = UUID(uuidString: entity.uuid) else { return nil }
        return HeadDetection(
            id: uuid,
            assetIdentifier: entity.assetIdentifier,
            box: NormalizedBox(
                minX: entity.minX,
                minY: entity.minY,
                maxX: entity.maxX,
                maxY: entity.maxY
            ),
            confidence: entity.confidence,
            embedding: entity.embedding ?? [],
            characterID: entity.characterID == 0 ? nil : entity.characterID,
            unresolvedGroupID: entity.unresolvedGroupUUID.flatMap(
                UUID.init(uuidString:)
            )
        )
    }

    static func photo(_ entity: PhotoAssetEntity) -> PhotoAssetRecord {
        PhotoAssetRecord(
            id: entity.assetIdentifier,
            modificationDate: entity.modificationTimestamp == 0
                ? nil
                : Date(timeIntervalSince1970: entity.modificationTimestamp),
            state: ProcessingState(rawValue: entity.stateRaw) ?? .failed,
            errorMessage: entity.errorMessage
        )
    }

    static func duplicateImageGroups(
        _ entities: [DuplicateImageEntity]
    ) -> [DuplicateImageGroup] {
        let currentEntities = entities.filter {
            $0.detectorVersion == DuplicateImageDetector.persistenceVersion
        }
        return Dictionary(
            grouping: currentEntities,
            by: \.groupIdentifier
        ).values
            .sorted {
                ($0.map(\.groupPosition).min() ?? .max)
                    < ($1.map(\.groupPosition).min() ?? .max)
            }
            .compactMap { groupEntities in
                let ordered = groupEntities.sorted {
                    $0.assetPosition < $1.assetPosition
                }
                guard ordered.count > 1,
                      let first = ordered.first else {
                    return nil
                }
                return DuplicateImageGroup(
                    assets: ordered.map {
                        PhotoAssetDetails(
                            assetIdentifier: $0.assetIdentifier,
                            pixelWidth: $0.pixelWidth,
                            pixelHeight: $0.pixelHeight,
                            format: $0.format,
                            creationDate: $0.hasCreationDate
                                ? Date(
                                    timeIntervalSince1970:
                                        $0.creationTimestamp
                                )
                                : nil
                        )
                    },
                    minimumSimilarity: first.minimumSimilarity
                )
            }
    }

    static func unresolvedClusters(
        _ entities: [UnresolvedClusterEntity],
        validHeadIDs: Set<UUID>,
        validCharacterIDs: Set<UInt64>,
        persistenceVersion: String
    ) -> [ClusterResult] {
        let currentEntities = entities.filter {
            $0.persistenceVersion == persistenceVersion
        }
        guard currentEntities.count == entities.count else { return [] }

        let clusters = currentEntities.sorted { $0.position < $1.position }
            .compactMap { entity -> ClusterResult? in
                let storedHeadIDs = entity.headUUIDs.split(separator: "\n")
                let headIDs = storedHeadIDs
                    .compactMap { UUID(uuidString: String($0)) }
                guard !headIDs.isEmpty,
                      headIDs.count == storedHeadIDs.count,
                      headIDs.allSatisfy(validHeadIDs.contains),
                      let representativeHeadID = UUID(
                        uuidString: entity.representativeHeadUUID
                      ),
                      headIDs.contains(representativeHeadID),
                      entity.mergedEmbedding?.count
                        == AppConstants.embeddingDimensions else {
                    return nil
                }

                let characterMatch: ClusterCharacterMatch?
                if entity.matchedCharacterID == 0 {
                    characterMatch = nil
                } else {
                    guard validCharacterIDs.contains(entity.matchedCharacterID)
                    else { return nil }
                    characterMatch = ClusterCharacterMatch(
                        characterID: entity.matchedCharacterID,
                        matchPercentage: entity.matchPercentage
                    )
                }
                return ClusterResult(
                    id: entity.clusterID,
                    label: entity.label,
                    headIDs: headIDs,
                    representativeHeadID: representativeHeadID,
                    mergedEmbedding: entity.mergedEmbedding ?? [],
                    characterMatch: characterMatch
                )
            }
        guard clusters.count == entities.count else { return [] }
        return clusters
    }

    static func entity(_ head: HeadDetection) -> DetectedHeadEntity {
        let entity = DetectedHeadEntity()
        entity.uuid = head.id.uuidString
        entity.assetIdentifier = head.assetIdentifier
        entity.minX = head.box.minX
        entity.minY = head.box.minY
        entity.maxX = head.box.maxX
        entity.maxY = head.box.maxY
        entity.confidence = head.confidence
        entity.embedding = head.embedding
        entity.characterID = head.characterID ?? 0
        entity.unresolvedGroupUUID = head.unresolvedGroupID?.uuidString
        return entity
    }

    static func entity(
        _ cluster: ClusterResult,
        position: Int,
        persistenceVersion: String
    ) -> UnresolvedClusterEntity {
        let entity = UnresolvedClusterEntity()
        entity.clusterID = cluster.id
        entity.position = position
        entity.label = cluster.label
        entity.headUUIDs = cluster.headIDs.map(\.uuidString).joined(separator: "\n")
        entity.representativeHeadUUID = cluster.representativeHeadID.uuidString
        entity.mergedEmbedding = cluster.mergedEmbedding
        entity.matchedCharacterID = cluster.characterMatch?.characterID ?? 0
        entity.matchPercentage = cluster.characterMatch?.matchPercentage ?? 0
        entity.persistenceVersion = persistenceVersion
        return entity
    }
}
