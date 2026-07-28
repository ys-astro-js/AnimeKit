import Foundation
import ObjectBox

actor ObjectBoxCharacterRepository: CharacterRepository {
    private let store: Store
    private let photoBox: Box<PhotoAssetEntity>
    private let headBox: Box<DetectedHeadEntity>
    private let characterBox: Box<CharacterEntity>
    private let syncCursorBox: Box<PhotoSyncCursorEntity>
    private let duplicateImageBox: Box<DuplicateImageEntity>

    init(directory: URL? = nil) throws {
        let resolvedDirectory: URL
        if let directory {
            resolvedDirectory = directory
        } else {
            resolvedDirectory = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("AnimeAlbumObjectBox", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: resolvedDirectory, withIntermediateDirectories: true)
        let createdStore = try Store(directoryPath: resolvedDirectory.path)
        store = createdStore
        photoBox = createdStore.box(for: PhotoAssetEntity.self)
        headBox = createdStore.box(for: DetectedHeadEntity.self)
        characterBox = createdStore.box(for: CharacterEntity.self)
        syncCursorBox = createdStore.box(for: PhotoSyncCursorEntity.self)
        duplicateImageBox = createdStore.box(for: DuplicateImageEntity.self)
    }

    func snapshot() throws -> PersistenceSnapshot {
        let headEntities = try headBox.all()
        let heads = headEntities.compactMap(makeHead)
        let headsByCharacterID = Dictionary(
            grouping: headEntities.filter { $0.characterID != 0 },
            by: \.characterID
        )
        let characters = try characterBox.all().map { entity in
            try makeRecord(
                entity,
                heads: headsByCharacterID[entity.id, default: []]
            )
        }.sorted {
            $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
        return PersistenceSnapshot(
            characters: characters,
            heads: heads,
            photos: try photoBox.all().map(makePhoto),
            duplicateImageGroups: try makeDuplicateImageGroups(
                duplicateImageBox.all()
            )
        )
    }

    func savePhoto(_ photo: PhotoAssetRecord) throws {
        try upsertPhoto(photo)
    }

    private func upsertPhoto(_ photo: PhotoAssetRecord) throws {
        let query = try photoBox.query { PhotoAssetEntity.assetIdentifier == photo.id }.build()
        let entity = try query.findUnique() ?? PhotoAssetEntity()
        entity.assetIdentifier = photo.id
        entity.modificationTimestamp = photo.modificationDate?.timeIntervalSince1970 ?? 0
        entity.stateRaw = photo.state.rawValue
        entity.errorMessage = photo.errorMessage
        entity.modelVersion = AppConstants.modelVersion
        try photoBox.put(entity)
    }

    func replaceAnalyses(_ updates: [PhotoAnalysisUpdate]) throws {
        try store.runInTransaction {
            try removeDuplicateGroups(
                containing: Set(updates.map(\.photo.id))
            )
            for update in updates {
                let oldQuery = try headBox.query {
                    DetectedHeadEntity.assetIdentifier == update.photo.id
                }.build()
                _ = try headBox.remove(try oldQuery.find())
                for head in update.heads {
                    try headBox.put(makeEntity(head))
                }
                try upsertPhoto(update.photo)
            }
        }
    }

    func replaceDuplicateImageGroups(
        _ groups: [DuplicateImageGroup]
    ) throws {
        try store.runInTransaction {
            _ = try duplicateImageBox.removeAll()
            for (groupPosition, group) in groups.enumerated() {
                for (assetPosition, asset) in group.assets.enumerated() {
                    let entity = DuplicateImageEntity()
                    entity.groupIdentifier = group.id
                    entity.assetIdentifier = asset.assetIdentifier
                    entity.groupPosition = groupPosition
                    entity.assetPosition = assetPosition
                    entity.pixelWidth = asset.pixelWidth
                    entity.pixelHeight = asset.pixelHeight
                    entity.format = asset.format
                    entity.creationTimestamp =
                        asset.creationDate?.timeIntervalSince1970 ?? 0
                    entity.hasCreationDate = asset.creationDate != nil
                    entity.minimumSimilarity = group.minimumSimilarity
                    entity.detectorVersion =
                        DuplicateImageDetector.persistenceVersion
                    try duplicateImageBox.put(entity)
                }
            }
        }
    }

    func saveCharacters(_ characters: [CharacterRecord]) throws -> [CharacterRecord] {
        try store.runInTransaction {
            try characters.map { record in
                guard record.mergedEmbedding.count == AppConstants.embeddingDimensions else {
                    throw AnalysisError.invalidEmbeddingDimension(record.mergedEmbedding.count)
                }
                let entity = record.id == 0
                    ? CharacterEntity()
                    : (try characterBox.get(record.id) ?? CharacterEntity())
                entity.id = record.id
                entity.label = record.label
                entity.representativeAssetIdentifier = record.representativeAssetIdentifier
                entity.representativeHeadUUID = record.representativeHeadID.uuidString
                entity.albumIdentifier = record.albumIdentifier
                entity.mergedEmbedding = record.mergedEmbedding
                let id = try characterBox.put(entity)
                var saved = record
                saved.id = id
                return saved
            }
        }
    }

    func character(id: UInt64) throws -> CharacterRecord? {
        guard let entity = try characterBox.get(id) else { return nil }
        let members = try headBox.query {
            DetectedHeadEntity.characterID == id
        }.build().find()
        return try makeRecord(entity, heads: members)
    }

    func heads(characterID: UInt64) throws -> [HeadDetection] {
        try headBox.query {
            DetectedHeadEntity.characterID == characterID
        }.build().find().compactMap(makeHead)
    }

    func assetsNeedingProcessing(
        _ photos: [PhotoAssetRecord]
    ) throws -> [PhotoAssetRecord] {
        guard !photos.isEmpty else { return [] }
        let identifiers = photos.map(\.id)
        let query = try photoBox.query {
            PhotoAssetEntity.assetIdentifier.isIn(identifiers)
        }.build()
        let existing = Dictionary(
            uniqueKeysWithValues: try query.find().map {
                ($0.assetIdentifier, $0)
            }
        )
        return photos.filter { photo in
            guard let entity = existing[photo.id] else { return true }
            let incomingTimestamp = photo.modificationDate?.timeIntervalSince1970 ?? 0
            return entity.stateRaw != ProcessingState.processed.rawValue
                || abs(entity.modificationTimestamp - incomingTimestamp) > 0.001
                || entity.modelVersion != AppConstants.modelVersion
        }
    }

    func removeAssets(_ identifiers: Set<String>) throws -> Set<UInt64> {
        guard !identifiers.isEmpty else { return [] }
        let identifiers = Array(identifiers)
        return try store.runInTransaction {
            try removeDuplicateGroups(containing: Set(identifiers))
            var affectedCharacterIDs = Set<UInt64>()
            let headQuery = try headBox.query {
                DetectedHeadEntity.assetIdentifier.isIn(identifiers)
            }.build()
            let removedHeads = try headQuery.find()
            for head in removedHeads {
                if head.characterID != 0 {
                    affectedCharacterIDs.insert(head.characterID)
                }
            }
            _ = try headBox.remove(removedHeads)
            let photoQuery = try photoBox.query {
                PhotoAssetEntity.assetIdentifier.isIn(identifiers)
            }.build()
            _ = try photoBox.remove(try photoQuery.find())
            return affectedCharacterIDs
        }
    }

    func deleteUnassignedHeads(_ identifiers: Set<UUID>) throws {
        guard !identifiers.isEmpty else { return }
        let uuidStrings = identifiers.map(\.uuidString)
        try store.runInTransaction {
            let query = try headBox.query {
                DetectedHeadEntity.uuid.isIn(uuidStrings)
                    && DetectedHeadEntity.characterID == 0
            }.build()
            let heads = try query.find()
            try removeDuplicateGroups(
                containing: Set(heads.map(\.assetIdentifier))
            )
            _ = try headBox.remove(heads)
        }
    }

    func resetUnassignedAnalysis() throws -> Int {
        let allHeads = try headBox.all()
        let unassignedHeads = allHeads.filter { $0.characterID == 0 }
        let assetsWithAssignedHeads = Set(
            allHeads.lazy.filter { $0.characterID != 0 }.map(\.assetIdentifier)
        )

        try store.runInTransaction {
            try removeDuplicateGroups(
                containing: Set(unassignedHeads.map(\.assetIdentifier))
            )
            for head in unassignedHeads {
                try headBox.remove(head.id)
            }

            // Keep a photo checkpoint when that photo already contains a published character.
            // Otherwise the same asset becomes selectable for a clean re-analysis.
            for photo in try photoBox.all()
            where !assetsWithAssignedHeads.contains(photo.assetIdentifier) {
                try photoBox.remove(photo.id)
            }
        }

        return unassignedHeads.count
    }

    func deleteCharacter(_ id: UInt64) throws {
        try store.runInTransaction {
            let query = try headBox.query {
                DetectedHeadEntity.characterID == id
            }.build()
            for head in try query.find() {
                head.characterID = 0
                head.unresolvedGroupUUID = nil
                try headBox.put(head)
            }
            if try characterBox.get(id) != nil {
                try characterBox.remove(id)
            }
        }
    }

    func nearestCharacters(to embedding: [Float], count: Int) throws -> [(CharacterRecord, Float)] {
        guard embedding.count == AppConstants.embeddingDimensions else {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        let query = try characterBox.query {
            CharacterEntity.mergedEmbedding.nearestNeighbors(queryVector: embedding, maxCount: count)
        }.build()
        return try query.findWithScores().map { result in
            (try makeRecord(result.object, heads: []), Float(result.score))
        }
    }

    func replaceCharacterAssignments(_ assignments: [UUID: UInt64?]) throws {
        guard !assignments.isEmpty else { return }
        let assignmentsByUUID = Dictionary(
            uniqueKeysWithValues: assignments.map { ($0.key.uuidString, $0.value) }
        )
        try store.runInTransaction {
            let query = try headBox.query {
                DetectedHeadEntity.uuid.isIn(Array(assignmentsByUUID.keys))
            }.build()
            for entity in try query.find() {
                guard let characterID = assignmentsByUUID[entity.uuid] else {
                    continue
                }
                entity.characterID = characterID ?? 0
                entity.unresolvedGroupUUID = nil
                try headBox.put(entity)
            }
        }
    }

    func replaceUnresolvedGroupAssignments(
        _ assignments: [UUID: UUID?]
    ) throws {
        guard !assignments.isEmpty else { return }
        let assignmentsByUUID = Dictionary(
            uniqueKeysWithValues: assignments.map {
                ($0.key.uuidString, $0.value?.uuidString)
            }
        )
        try store.runInTransaction {
            let query = try headBox.query {
                DetectedHeadEntity.uuid.isIn(Array(assignmentsByUUID.keys))
                    && DetectedHeadEntity.characterID == 0
            }.build()
            for entity in try query.find() {
                entity.unresolvedGroupUUID = assignmentsByUUID[entity.uuid] ?? nil
                try headBox.put(entity)
            }
        }
    }

    func syncCursor() throws -> PhotoSyncCursor? {
        guard let entity = try syncCursorBox.all().first else { return nil }
        return PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: entity.creationTimestamp),
            processedIdentifiersAtDate: Set(
                entity.processedIdentifiersAtTimestamp?
                    .split(separator: "\n")
                    .map(String.init) ?? []
            )
        )
    }

    func saveSyncCursor(_ cursor: PhotoSyncCursor) throws {
        let entity = try syncCursorBox.all().first ?? PhotoSyncCursorEntity()
        entity.creationTimestamp = cursor.creationDate.timeIntervalSince1970
        entity.processedIdentifiersAtTimestamp = cursor.processedIdentifiersAtDate
            .sorted()
            .joined(separator: "\n")
        try syncCursorBox.put(entity)
    }

    func resetAlbumDatabase(at cursor: PhotoSyncCursor) throws {
        try store.runInTransaction {
            _ = try headBox.removeAll()
            _ = try characterBox.removeAll()
            _ = try photoBox.removeAll()
            _ = try syncCursorBox.removeAll()
            _ = try duplicateImageBox.removeAll()

            let entity = PhotoSyncCursorEntity()
            entity.creationTimestamp = cursor.creationDate.timeIntervalSince1970
            entity.processedIdentifiersAtTimestamp = cursor.processedIdentifiersAtDate
                .sorted()
                .joined(separator: "\n")
            _ = try syncCursorBox.put(entity)
        }
    }

    private func makeRecord(_ entity: CharacterEntity, heads: [DetectedHeadEntity]) throws -> CharacterRecord {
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

    private func makeHead(_ entity: DetectedHeadEntity) -> HeadDetection? {
        guard let uuid = UUID(uuidString: entity.uuid) else { return nil }
        return HeadDetection(
            id: uuid,
            assetIdentifier: entity.assetIdentifier,
            box: NormalizedBox(minX: entity.minX, minY: entity.minY, maxX: entity.maxX, maxY: entity.maxY),
            confidence: entity.confidence,
            embedding: entity.embedding ?? [],
            characterID: entity.characterID == 0 ? nil : entity.characterID,
            unresolvedGroupID: entity.unresolvedGroupUUID.flatMap(
                UUID.init(uuidString:)
            )
        )
    }

    private func makePhoto(_ entity: PhotoAssetEntity) -> PhotoAssetRecord {
        PhotoAssetRecord(
            id: entity.assetIdentifier,
            modificationDate: entity.modificationTimestamp == 0
                ? nil
                : Date(timeIntervalSince1970: entity.modificationTimestamp),
            state: ProcessingState(rawValue: entity.stateRaw) ?? .failed,
            errorMessage: entity.errorMessage
        )
    }

    private func makeDuplicateImageGroups(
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

    private func removeDuplicateGroups(
        containing assetIdentifiers: Set<String>
    ) throws {
        guard !assetIdentifiers.isEmpty else { return }
        let memberships = try duplicateImageBox.query {
            DuplicateImageEntity.assetIdentifier.isIn(
                Array(assetIdentifiers)
            )
        }.build().find()
        let groupIdentifiers = Set(memberships.map(\.groupIdentifier))
        guard !groupIdentifiers.isEmpty else { return }
        let groups = try duplicateImageBox.query {
            DuplicateImageEntity.groupIdentifier.isIn(
                Array(groupIdentifiers)
            )
        }.build().find()
        _ = try duplicateImageBox.remove(groups)
    }

    private func makeEntity(_ head: HeadDetection) -> DetectedHeadEntity {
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
}
