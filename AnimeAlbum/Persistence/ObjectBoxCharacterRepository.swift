import Foundation
import ObjectBox

actor ObjectBoxCharacterRepository: CharacterRepository {
    private let store: Store
    private let photoBox: Box<PhotoAssetEntity>
    private let headBox: Box<DetectedHeadEntity>
    private let characterBox: Box<CharacterEntity>
    private let analysisRunBox: Box<AnalysisRunEntity>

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
        analysisRunBox = createdStore.box(for: AnalysisRunEntity.self)
    }

    func savePhoto(_ photo: PhotoAssetRecord) throws {
        let query = try photoBox.query { PhotoAssetEntity.assetIdentifier == photo.id }.build()
        let entity = try query.findUnique() ?? PhotoAssetEntity()
        entity.assetIdentifier = photo.id
        entity.modificationTimestamp = photo.modificationDate?.timeIntervalSince1970 ?? 0
        entity.stateRaw = photo.state.rawValue
        entity.errorMessage = photo.errorMessage
        entity.modelVersion = AppConstants.modelVersion
        try photoBox.put(entity)
    }

    func replaceHeads(for assetIdentifier: String, with heads: [HeadDetection]) throws -> Set<UInt64> {
        let oldQuery = try headBox.query { DetectedHeadEntity.assetIdentifier == assetIdentifier }.build()
        let oldHeads = try oldQuery.find()
        let oldCharacterIDs = Set(oldHeads.map(\.characterID).filter { $0 != 0 })
        for oldHead in oldHeads { try headBox.remove(oldHead.id) }
        for head in heads {
            let uuid = head.id.uuidString
            let query = try headBox.query { DetectedHeadEntity.uuid == uuid }.build()
            let entity = try query.findUnique() ?? DetectedHeadEntity()
            entity.uuid = uuid
            entity.assetIdentifier = head.assetIdentifier
            entity.minX = head.box.minX
            entity.minY = head.box.minY
            entity.maxX = head.box.maxX
            entity.maxY = head.box.maxY
            entity.confidence = head.confidence
            entity.embedding = head.embedding
            entity.characterID = head.characterID ?? 0
            entity.unresolvedGroupUUID = head.unresolvedGroupID?.uuidString
            try headBox.put(entity)
        }
        return oldCharacterIDs
    }

    func saveCharacters(_ characters: [CharacterRecord]) throws -> [CharacterRecord] {
        try characters.map { record in
            guard record.mergedEmbedding.count == AppConstants.embeddingDimensions else {
                throw AnalysisError.invalidEmbeddingDimension(record.mergedEmbedding.count)
            }
            let entity = record.id == 0 ? CharacterEntity() : (try characterBox.get(record.id) ?? CharacterEntity())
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

    func allCharacters() throws -> [CharacterRecord] {
        let heads = try headBox.all()
        return try characterBox.all().map { entity in
            try makeRecord(entity, heads: heads)
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    func allHeads() throws -> [HeadDetection] {
        try headBox.all().compactMap(makeHead)
    }

    func allPhotos() throws -> [PhotoAssetRecord] {
        try photoBox.all().map { entity in
            PhotoAssetRecord(
                id: entity.assetIdentifier,
                modificationDate: entity.modificationTimestamp == 0 ? nil : Date(timeIntervalSince1970: entity.modificationTimestamp),
                state: ProcessingState(rawValue: entity.stateRaw) ?? .failed,
                errorMessage: entity.errorMessage
            )
        }
    }

    func processedAssetIdentifiers() throws -> Set<String> {
        let query = try photoBox.query { PhotoAssetEntity.stateRaw == ProcessingState.processed.rawValue }.build()
        return Set(try query.find().map(\.assetIdentifier))
    }

    func needsProcessing(_ photo: PhotoAssetRecord) throws -> Bool {
        let query = try photoBox.query { PhotoAssetEntity.assetIdentifier == photo.id }.build()
        guard let entity = try query.findUnique() else { return true }
        let incomingTimestamp = photo.modificationDate?.timeIntervalSince1970 ?? 0
        return entity.stateRaw != ProcessingState.processed.rawValue
            || abs(entity.modificationTimestamp - incomingTimestamp) > 0.001
            || entity.modelVersion != AppConstants.modelVersion
    }

    func removeAssets(_ identifiers: Set<String>) throws -> Set<UInt64> {
        var affectedCharacterIDs = Set<UInt64>()
        for identifier in identifiers {
            let headQuery = try headBox.query { DetectedHeadEntity.assetIdentifier == identifier }.build()
            for head in try headQuery.find() {
                if head.characterID != 0 { affectedCharacterIDs.insert(head.characterID) }
                try headBox.remove(head.id)
            }
            let photoQuery = try photoBox.query { PhotoAssetEntity.assetIdentifier == identifier }.build()
            if let photo = try photoQuery.findUnique() { try photoBox.remove(photo.id) }
        }
        return affectedCharacterIDs
    }

    func deleteUnassignedHeads(_ identifiers: Set<UUID>) throws {
        for identifier in identifiers {
            let query = try headBox.query { DetectedHeadEntity.uuid == identifier.uuidString }.build()
            if let head = try query.findUnique(), head.characterID == 0 {
                try headBox.remove(head.id)
            }
        }
    }

    func resetUnassignedAnalysis() throws -> Int {
        let allHeads = try headBox.all()
        let unassignedHeads = allHeads.filter { $0.characterID == 0 }
        let assetsWithAssignedHeads = Set(
            allHeads.lazy.filter { $0.characterID != 0 }.map(\.assetIdentifier)
        )

        for head in unassignedHeads {
            try headBox.remove(head.id)
        }

        // Keep a photo checkpoint when that photo already contains a published character.
        // Otherwise the same asset becomes selectable for a clean re-analysis.
        // Also clear zero-detection, skipped, and failed photo checkpoints. They do not
        // have a head row, but must become selectable when starting over.
        for photo in try photoBox.all()
        where !assetsWithAssignedHeads.contains(photo.assetIdentifier) {
            try photoBox.remove(photo.id)
        }

        return unassignedHeads.count
    }

    func deleteCharacter(_ id: UInt64) throws {
        if try characterBox.get(id) != nil { try characterBox.remove(id) }
    }

    func nearestCharacters(to embedding: [Float], count: Int) throws -> [(CharacterRecord, Float)] {
        guard embedding.count == AppConstants.embeddingDimensions else {
            throw AnalysisError.invalidEmbeddingDimension(embedding.count)
        }
        let query = try characterBox.query {
            CharacterEntity.mergedEmbedding.nearestNeighbors(queryVector: embedding, maxCount: count)
        }.build()
        let heads = try headBox.all()
        return try query.findWithScores().map { result in
            (try makeRecord(result.object, heads: heads), Float(result.score))
        }
    }

    func replaceCharacterAssignments(_ assignments: [UUID: UInt64?]) throws {
        for (uuid, characterID) in assignments {
            let query = try headBox.query { DetectedHeadEntity.uuid == uuid.uuidString }.build()
            guard let entity = try query.findUnique() else { continue }
            entity.characterID = characterID ?? 0
            entity.unresolvedGroupUUID = nil
            try headBox.put(entity)
        }
    }

    func replaceUnresolvedGroupAssignments(
        _ assignments: [UUID: UUID?]
    ) throws {
        for (uuid, groupID) in assignments {
            let query = try headBox.query {
                DetectedHeadEntity.uuid == uuid.uuidString
            }.build()
            guard let entity = try query.findUnique(),
                  entity.characterID == 0 else { continue }
            entity.unresolvedGroupUUID = groupID?.uuidString
            try headBox.put(entity)
        }
    }

    func saveAnalysisRun(_ run: AnalysisRunRecord) throws -> AnalysisRunRecord {
        let entity = run.id == 0 ? AnalysisRunEntity() : (try analysisRunBox.get(run.id) ?? AnalysisRunEntity())
        entity.id = run.id
        entity.startedTimestamp = run.startedAt.timeIntervalSince1970
        entity.finishedTimestamp = run.finishedAt?.timeIntervalSince1970 ?? 0
        entity.detectorRevision = AppConstants.detectorRevision
        entity.ccipRevision = AppConstants.ccipModelVersion
        entity.preprocessingVersion = AppConstants.preprocessingVersion
        entity.total = run.progress.total
        entity.processed = run.progress.processed
        entity.skipped = run.progress.skipped
        entity.failed = run.progress.failed
        entity.currentAssetIdentifier = run.progress.currentAssetIdentifier
        let id = try analysisRunBox.put(entity)
        var saved = run
        saved.id = id
        return saved
    }

    func latestAnalysisRun() throws -> AnalysisRunRecord? {
        guard let entity = try analysisRunBox.all().max(by: { $0.startedTimestamp < $1.startedTimestamp }) else { return nil }
        return AnalysisRunRecord(
            id: entity.id,
            startedAt: Date(timeIntervalSince1970: entity.startedTimestamp),
            finishedAt: entity.finishedTimestamp == 0 ? nil : Date(timeIntervalSince1970: entity.finishedTimestamp),
            modelVersion: "\(entity.detectorRevision):\(entity.ccipRevision):\(entity.preprocessingVersion)",
            progress: AnalysisProgress(
                total: entity.total,
                processed: entity.processed,
                skipped: entity.skipped,
                failed: entity.failed,
                currentAssetIdentifier: entity.currentAssetIdentifier
            )
        )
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
            memberHeadIDs: heads.filter { $0.characterID == entity.id }.compactMap { UUID(uuidString: $0.uuid) }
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
}
