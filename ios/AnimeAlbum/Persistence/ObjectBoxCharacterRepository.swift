import Foundation
import ObjectBox

actor ObjectBoxCharacterRepository: CharacterRepository {
    private let store: Store
    private let photoBox: Box<PhotoAssetEntity>
    private let headBox: Box<DetectedHeadEntity>
    private let characterBox: Box<CharacterEntity>
    private let syncCursorBox: Box<PhotoSyncCursorEntity>
    private let duplicateImageBox: Box<DuplicateImageEntity>
    private let duplicateImageHashBox: Box<DuplicateImageHashEntity>
    private let unresolvedClusterBox: Box<UnresolvedClusterEntity>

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
        duplicateImageHashBox = createdStore.box(
            for: DuplicateImageHashEntity.self
        )
        unresolvedClusterBox = createdStore.box(
            for: UnresolvedClusterEntity.self
        )
    }

    // MARK: - Snapshot and photo analysis transactions

    func snapshot(
        unresolvedClusteringVersion: String = UnresolvedClustering
            .defaultPersistenceVersion
    ) throws -> PersistenceSnapshot {
        let headEntities = try headBox.all()
        let heads = headEntities.compactMap(ObjectBoxRecordMapper.head)
        let headsByCharacterID = Dictionary(
            grouping: headEntities.filter { $0.characterID != 0 },
            by: \.characterID
        )
        let characters = try characterBox.all().map { entity in
            try ObjectBoxRecordMapper.character(
                entity,
                heads: headsByCharacterID[entity.id, default: []]
            )
        }.sorted {
            $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
        return PersistenceSnapshot(
            characters: characters,
            heads: heads,
            photos: try photoBox.all().map(ObjectBoxRecordMapper.photo),
            duplicateImageGroups: try ObjectBoxRecordMapper.duplicateImageGroups(
                duplicateImageBox.all()
            ),
            unresolvedClusters: try ObjectBoxRecordMapper.unresolvedClusters(
                unresolvedClusterBox.all(),
                validHeadIDs: Set(
                    heads.lazy.filter { $0.characterID == nil }.map(\.id)
                ),
                validCharacterIDs: Set(characters.map(\.id)),
                persistenceVersion: unresolvedClusteringVersion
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
        guard !updates.isEmpty else { return }
        try store.runInTransaction {
            try invalidateUnresolvedClusterCache()
            try removeDuplicateGroups(
                containing: Set(updates.map(\.photo.id))
            )
            for update in updates {
                let oldQuery = try headBox.query {
                    DetectedHeadEntity.assetIdentifier == update.photo.id
                }.build()
                _ = try headBox.remove(try oldQuery.find())
                for head in update.heads {
                    try headBox.put(ObjectBoxRecordMapper.entity(head))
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

    func replaceUnresolvedClusters(
        _ clusters: [ClusterResult],
        persistenceVersion: String = UnresolvedClustering
            .defaultPersistenceVersion
    ) throws {
        let validHeadIDs = Set(
            try headBox.all()
                .filter { $0.characterID == 0 }
                .compactMap { UUID(uuidString: $0.uuid) }
        )
        let validCharacterIDs = Set(try characterBox.all().map(\.id))
        guard clusters.allSatisfy({ cluster in
            !cluster.headIDs.isEmpty
                && cluster.headIDs.allSatisfy(validHeadIDs.contains)
                && cluster.headIDs.contains(cluster.representativeHeadID)
                && cluster.mergedEmbedding.count
                    == AppConstants.embeddingDimensions
                && cluster.characterMatch.map {
                    validCharacterIDs.contains($0.characterID)
                } ?? true
        }) else {
            throw AnalysisError.invalidModelOutput("검토 필요 클러스터 캐시")
        }

        try store.runInTransaction {
            _ = try unresolvedClusterBox.removeAll()
            for (position, cluster) in clusters.enumerated() {
                try unresolvedClusterBox.put(
                    ObjectBoxRecordMapper.entity(
                        cluster,
                        position: position,
                        persistenceVersion: persistenceVersion
                    )
                )
            }
        }
    }

    func duplicateImageHashes(
        for photos: [PhotoAssetRecord]
    ) throws -> [PDQPhotoHash] {
        guard !photos.isEmpty else { return [] }
        let photosByIdentifier = Dictionary(
            uniqueKeysWithValues: photos.map { ($0.id, $0) }
        )
        let entities = try duplicateImageHashBox.query {
            DuplicateImageHashEntity.assetIdentifier.isIn(
                Array(photosByIdentifier.keys)
            )
        }.build().find()
        return entities.compactMap { entity in
            guard entity.detectorVersion
                    == DuplicateImageDetector.hashPersistenceVersion,
                  let photo = photosByIdentifier[entity.assetIdentifier],
                  Self.modificationDate(
                    photo.modificationDate,
                    matchesTimestamp: entity.sourceModificationTimestamp,
                    hasDate: entity.hasSourceModificationDate
                  ) else {
                return nil
            }
            return PDQPhotoHash(
                assetIdentifier: entity.assetIdentifier,
                hash: PDQHash(words: [
                    UInt64(bitPattern: entity.hashWord0),
                    UInt64(bitPattern: entity.hashWord1),
                    UInt64(bitPattern: entity.hashWord2),
                    UInt64(bitPattern: entity.hashWord3),
                ]),
                quality: entity.quality
            )
        }
    }

    func saveDuplicateImageHashes(
        _ records: [PDQPhotoHashRecord]
    ) throws {
        guard !records.isEmpty else { return }
        try store.runInTransaction {
            for record in records {
                let photoHash = record.photoHash
                let query = try duplicateImageHashBox.query {
                    DuplicateImageHashEntity.assetIdentifier
                        == photoHash.assetIdentifier
                }.build()
                let entity = try query.findUnique()
                    ?? DuplicateImageHashEntity()
                entity.assetIdentifier = photoHash.assetIdentifier
                entity.hashWord0 = Int64(
                    bitPattern: photoHash.hash.words[0]
                )
                entity.hashWord1 = Int64(
                    bitPattern: photoHash.hash.words[1]
                )
                entity.hashWord2 = Int64(
                    bitPattern: photoHash.hash.words[2]
                )
                entity.hashWord3 = Int64(
                    bitPattern: photoHash.hash.words[3]
                )
                entity.quality = photoHash.quality
                entity.sourceModificationTimestamp = record
                    .sourceModificationDate?.timeIntervalSince1970 ?? 0
                entity.hasSourceModificationDate =
                    record.sourceModificationDate != nil
                entity.detectorVersion =
                    DuplicateImageDetector.hashPersistenceVersion
                try duplicateImageHashBox.put(entity)
            }
        }
    }

    // MARK: - Character lookup and assignment

    func saveCharacters(_ characters: [CharacterRecord]) throws -> [CharacterRecord] {
        try store.runInTransaction {
            let changesClusterMatching = try characters.contains { character in
                guard character.id != 0,
                      let stored = try characterBox.get(character.id) else {
                    return true
                }
                return stored.mergedEmbedding != character.mergedEmbedding
            }
            if changesClusterMatching {
                try invalidateUnresolvedClusterCache()
            }
            return try characters.map(saveCharacter)
        }
    }

    func importCharacterData(
        _ archive: CharacterDataArchive,
        mode: CharacterDataImportMode
    ) throws {
        let importedCharacters = try archive.characterRecords()
        try store.runInTransaction {
            try invalidateUnresolvedClusterCache()
            switch mode {
            case .merge:
                var storedLabels = try characterBox.all().map(\.label)
                for character in importedCharacters {
                    guard !storedLabels.contains(where: {
                        CharacterRecord.labelsMatch($0, character.label)
                    }) else {
                        continue
                    }
                    _ = try saveCharacter(character)
                    storedLabels.append(character.label)
                }
            case .replace:
                for head in try headBox.all() where head.characterID != 0 {
                    head.characterID = 0
                    head.unresolvedGroupUUID = nil
                    try headBox.put(head)
                }
                _ = try characterBox.removeAll()
                for character in importedCharacters {
                    _ = try saveCharacter(character)
                }
            }
        }
    }

    func character(id: UInt64) throws -> CharacterRecord? {
        guard let entity = try characterBox.get(id) else { return nil }
        let members = try headBox.query {
            DetectedHeadEntity.characterID == id
        }.build().find()
        return try ObjectBoxRecordMapper.character(entity, heads: members)
    }

    func heads(characterID: UInt64) throws -> [HeadDetection] {
        try headBox.query {
            DetectedHeadEntity.characterID == characterID
        }.build().find().compactMap(ObjectBoxRecordMapper.head)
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
            try invalidateUnresolvedClusterCache()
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
            let hashQuery = try duplicateImageHashBox.query {
                DuplicateImageHashEntity.assetIdentifier.isIn(identifiers)
            }.build()
            _ = try duplicateImageHashBox.remove(try hashQuery.find())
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
            if !heads.isEmpty {
                try invalidateUnresolvedClusterCache()
            }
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
            if !unassignedHeads.isEmpty {
                try invalidateUnresolvedClusterCache()
            }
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
                let hashQuery = try duplicateImageHashBox.query {
                    DuplicateImageHashEntity.assetIdentifier
                        == photo.assetIdentifier
                }.build()
                _ = try duplicateImageHashBox.remove(try hashQuery.find())
                try photoBox.remove(photo.id)
            }
        }

        return unassignedHeads.count
    }

    func deleteCharacter(_ id: UInt64) throws {
        try store.runInTransaction {
            try invalidateUnresolvedClusterCache()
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
            (
                try ObjectBoxRecordMapper.character(
                    result.object,
                    heads: []
                ),
                Float(result.score)
            )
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
            let entities = try query.find()
            if !entities.isEmpty {
                try invalidateUnresolvedClusterCache()
            }
            for entity in entities {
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
            let entities = try query.find()
            if !entities.isEmpty {
                try invalidateUnresolvedClusterCache()
            }
            for entity in entities {
                entity.unresolvedGroupUUID = assignmentsByUUID[entity.uuid] ?? nil
                try headBox.put(entity)
            }
        }
    }

    // MARK: - Synchronization cursor and database reset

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
            _ = try duplicateImageHashBox.removeAll()
            _ = try unresolvedClusterBox.removeAll()

            let entity = PhotoSyncCursorEntity()
            entity.creationTimestamp = cursor.creationDate.timeIntervalSince1970
            entity.processedIdentifiersAtTimestamp = cursor.processedIdentifiersAtDate
                .sorted()
                .joined(separator: "\n")
            _ = try syncCursorBox.put(entity)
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

    private func invalidateUnresolvedClusterCache() throws {
        _ = try unresolvedClusterBox.removeAll()
    }

    private static func modificationDate(
        _ date: Date?,
        matchesTimestamp timestamp: Double,
        hasDate: Bool
    ) -> Bool {
        guard let date else { return !hasDate }
        return hasDate
            && abs(date.timeIntervalSince1970 - timestamp) <= 0.001
    }

    private func saveCharacter(
        _ record: CharacterRecord
    ) throws -> CharacterRecord {
        guard record.mergedEmbedding.count == AppConstants.embeddingDimensions
        else {
            throw AnalysisError.invalidEmbeddingDimension(
                record.mergedEmbedding.count
            )
        }
        let entity = record.id == 0
            ? CharacterEntity()
            : (try characterBox.get(record.id) ?? CharacterEntity())
        entity.id = record.id
        entity.label = record.label
        entity.representativeAssetIdentifier =
            record.representativeAssetIdentifier
        entity.representativeHeadUUID = record.representativeHeadID.uuidString
        entity.albumIdentifier = record.albumIdentifier
        entity.mergedEmbedding = record.mergedEmbedding
        let id = try characterBox.put(entity)
        var saved = record
        saved.id = id
        return saved
    }

}
