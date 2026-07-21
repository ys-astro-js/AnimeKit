// Generated using the ObjectBox Swift Generator — https://objectbox.io
// DO NOT EDIT

// swiftlint:disable all
import ObjectBox
import Foundation

// MARK: - Entity metadata

extension AnalysisRunEntity: ObjectBox.Entity {}
extension CharacterEntity: ObjectBox.Entity {}
extension DetectedHeadEntity: ObjectBox.Entity {}
extension PhotoAssetEntity: ObjectBox.Entity {}

extension AnalysisRunEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = AnalysisRunEntity

    internal var _id: EntityId<AnalysisRunEntity> {
        return EntityId<AnalysisRunEntity>(self.id.value)
    }
}

extension AnalysisRunEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = AnalysisRunEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "AnalysisRunEntity", id: 1)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: AnalysisRunEntity.self, id: 1, uid: 8419715502622457088)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 3211107395819940096)
        try entityBuilder.addProperty(name: "startedTimestamp", type: PropertyType.double, id: 2, uid: 3592563658807407360)
        try entityBuilder.addProperty(name: "finishedTimestamp", type: PropertyType.double, id: 3, uid: 4027554308986973440)
        try entityBuilder.addProperty(name: "detectorRevision", type: PropertyType.string, id: 4, uid: 8287269145676350464)
        try entityBuilder.addProperty(name: "ccipRevision", type: PropertyType.string, id: 5, uid: 4113940814045957376)
        try entityBuilder.addProperty(name: "preprocessingVersion", type: PropertyType.string, id: 6, uid: 3350633006719801600)
        try entityBuilder.addProperty(name: "total", type: PropertyType.long, id: 7, uid: 7710669422291047168)
        try entityBuilder.addProperty(name: "processed", type: PropertyType.long, id: 8, uid: 845754101052262656)
        try entityBuilder.addProperty(name: "skipped", type: PropertyType.long, id: 9, uid: 1426710983920196608)
        try entityBuilder.addProperty(name: "failed", type: PropertyType.long, id: 10, uid: 6721853777435664384)
        try entityBuilder.addProperty(name: "currentAssetIdentifier", type: PropertyType.string, id: 11, uid: 4254742506351481856)

        try entityBuilder.lastProperty(id: 11, uid: 4254742506351481856)
    }
}

extension AnalysisRunEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.id == myId }
    internal static var id: Property<AnalysisRunEntity, Id, Id> { return Property<AnalysisRunEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.startedTimestamp > 1234 }
    internal static var startedTimestamp: Property<AnalysisRunEntity, Double, Void> { return Property<AnalysisRunEntity, Double, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.finishedTimestamp > 1234 }
    internal static var finishedTimestamp: Property<AnalysisRunEntity, Double, Void> { return Property<AnalysisRunEntity, Double, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.detectorRevision.startsWith("X") }
    internal static var detectorRevision: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.ccipRevision.startsWith("X") }
    internal static var ccipRevision: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.preprocessingVersion.startsWith("X") }
    internal static var preprocessingVersion: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.total > 1234 }
    internal static var total: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.processed > 1234 }
    internal static var processed: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 8, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.skipped > 1234 }
    internal static var skipped: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 9, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.failed > 1234 }
    internal static var failed: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 10, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { AnalysisRunEntity.currentAssetIdentifier.startsWith("X") }
    internal static var currentAssetIdentifier: Property<AnalysisRunEntity, String?, Void> { return Property<AnalysisRunEntity, String?, Void>(propertyId: 11, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == AnalysisRunEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<AnalysisRunEntity, Id, Id> { return Property<AnalysisRunEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .startedTimestamp > 1234 }

    internal static var startedTimestamp: Property<AnalysisRunEntity, Double, Void> { return Property<AnalysisRunEntity, Double, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .finishedTimestamp > 1234 }

    internal static var finishedTimestamp: Property<AnalysisRunEntity, Double, Void> { return Property<AnalysisRunEntity, Double, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .detectorRevision.startsWith("X") }

    internal static var detectorRevision: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .ccipRevision.startsWith("X") }

    internal static var ccipRevision: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .preprocessingVersion.startsWith("X") }

    internal static var preprocessingVersion: Property<AnalysisRunEntity, String, Void> { return Property<AnalysisRunEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .total > 1234 }

    internal static var total: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .processed > 1234 }

    internal static var processed: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 8, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .skipped > 1234 }

    internal static var skipped: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 9, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .failed > 1234 }

    internal static var failed: Property<AnalysisRunEntity, Int, Void> { return Property<AnalysisRunEntity, Int, Void>(propertyId: 10, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .currentAssetIdentifier.startsWith("X") }

    internal static var currentAssetIdentifier: Property<AnalysisRunEntity, String?, Void> { return Property<AnalysisRunEntity, String?, Void>(propertyId: 11, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `AnalysisRunEntity.EntityBindingType`.
internal final class AnalysisRunEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = AnalysisRunEntity
    internal typealias IdType = Id

    internal required init() {}

    internal func generatorBindingVersion() -> Int { 1 }

    internal func setEntityIdUnlessStruct(of entity: EntityType, to entityId: ObjectBox.Id) {
        entity.__setId(identifier: entityId)
    }

    internal func entityId(of entity: EntityType) -> ObjectBox.Id {
        return entity.id.value
    }

    internal func collect(fromEntity entity: EntityType, id: ObjectBox.Id,
                                  propertyCollector: ObjectBox.FlatBufferBuilder, store: ObjectBox.Store) throws {
        let propertyOffset_detectorRevision = propertyCollector.prepare(string: entity.detectorRevision)
        let propertyOffset_ccipRevision = propertyCollector.prepare(string: entity.ccipRevision)
        let propertyOffset_preprocessingVersion = propertyCollector.prepare(string: entity.preprocessingVersion)
        let propertyOffset_currentAssetIdentifier = propertyCollector.prepare(string: entity.currentAssetIdentifier)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.startedTimestamp, at: 2 + 2 * 2)
        propertyCollector.collect(entity.finishedTimestamp, at: 2 + 2 * 3)
        propertyCollector.collect(entity.total, at: 2 + 2 * 7)
        propertyCollector.collect(entity.processed, at: 2 + 2 * 8)
        propertyCollector.collect(entity.skipped, at: 2 + 2 * 9)
        propertyCollector.collect(entity.failed, at: 2 + 2 * 10)
        propertyCollector.collect(dataOffset: propertyOffset_detectorRevision, at: 2 + 2 * 4)
        propertyCollector.collect(dataOffset: propertyOffset_ccipRevision, at: 2 + 2 * 5)
        propertyCollector.collect(dataOffset: propertyOffset_preprocessingVersion, at: 2 + 2 * 6)
        propertyCollector.collect(dataOffset: propertyOffset_currentAssetIdentifier, at: 2 + 2 * 11)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = AnalysisRunEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.startedTimestamp = entityReader.read(at: 2 + 2 * 2)
        entity.finishedTimestamp = entityReader.read(at: 2 + 2 * 3)
        entity.detectorRevision = entityReader.read(at: 2 + 2 * 4)
        entity.ccipRevision = entityReader.read(at: 2 + 2 * 5)
        entity.preprocessingVersion = entityReader.read(at: 2 + 2 * 6)
        entity.total = entityReader.read(at: 2 + 2 * 7)
        entity.processed = entityReader.read(at: 2 + 2 * 8)
        entity.skipped = entityReader.read(at: 2 + 2 * 9)
        entity.failed = entityReader.read(at: 2 + 2 * 10)
        entity.currentAssetIdentifier = entityReader.read(at: 2 + 2 * 11)

        return entity
    }
}



extension CharacterEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = CharacterEntity

    internal var _id: EntityId<CharacterEntity> {
        return EntityId<CharacterEntity>(self.id.value)
    }
}

extension CharacterEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = CharacterEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "CharacterEntity", id: 2)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: CharacterEntity.self, id: 2, uid: 4952828992377713664)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 6301090156944169472)
        try entityBuilder.addProperty(name: "label", type: PropertyType.string, id: 2, uid: 1303960614630211840)
        try entityBuilder.addProperty(name: "representativeAssetIdentifier", type: PropertyType.string, id: 3, uid: 8368198061094693120)
        try entityBuilder.addProperty(name: "representativeHeadUUID", type: PropertyType.string, id: 4, uid: 9133897373070542592)
        try entityBuilder.addProperty(name: "albumIdentifier", type: PropertyType.string, id: 5, uid: 5641341280420980224)
        try entityBuilder.addProperty(name: "mergedEmbedding", type: PropertyType.floatVector, flags: [.indexed], id: 6, uid: 5114820911439968256, indexId: 1, indexUid: 6273637230691073536)
            .hnswParams(dimensions: 768, neighborsPerNode: 30, indexingSearchCount: 200, flags: nil, distanceType: HnswDistanceType.cosine, reparationBacklinkProbability: nil, vectorCacheHintSizeKB: 16384)

        try entityBuilder.lastProperty(id: 6, uid: 5114820911439968256)
    }
}

extension CharacterEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.id == myId }
    internal static var id: Property<CharacterEntity, Id, Id> { return Property<CharacterEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.label.startsWith("X") }
    internal static var label: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.representativeAssetIdentifier.startsWith("X") }
    internal static var representativeAssetIdentifier: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.representativeHeadUUID.startsWith("X") }
    internal static var representativeHeadUUID: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.albumIdentifier.startsWith("X") }
    internal static var albumIdentifier: Property<CharacterEntity, String?, Void> { return Property<CharacterEntity, String?, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { CharacterEntity.mergedEmbedding.isGreaterThan(value) }
    internal static var mergedEmbedding: Property<CharacterEntity, HnswIndexPropertyType, Void> { return Property<CharacterEntity, HnswIndexPropertyType, Void>(propertyId: 6, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == CharacterEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<CharacterEntity, Id, Id> { return Property<CharacterEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .label.startsWith("X") }

    internal static var label: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .representativeAssetIdentifier.startsWith("X") }

    internal static var representativeAssetIdentifier: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .representativeHeadUUID.startsWith("X") }

    internal static var representativeHeadUUID: Property<CharacterEntity, String, Void> { return Property<CharacterEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .albumIdentifier.startsWith("X") }

    internal static var albumIdentifier: Property<CharacterEntity, String?, Void> { return Property<CharacterEntity, String?, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .mergedEmbedding.isNotNil() }

    internal static var mergedEmbedding: Property<CharacterEntity, HnswIndexPropertyType, Void> { return Property<CharacterEntity, HnswIndexPropertyType, Void>(propertyId: 6, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `CharacterEntity.EntityBindingType`.
internal final class CharacterEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = CharacterEntity
    internal typealias IdType = Id

    internal required init() {}

    internal func generatorBindingVersion() -> Int { 1 }

    internal func setEntityIdUnlessStruct(of entity: EntityType, to entityId: ObjectBox.Id) {
        entity.__setId(identifier: entityId)
    }

    internal func entityId(of entity: EntityType) -> ObjectBox.Id {
        return entity.id.value
    }

    internal func collect(fromEntity entity: EntityType, id: ObjectBox.Id,
                                  propertyCollector: ObjectBox.FlatBufferBuilder, store: ObjectBox.Store) throws {
        let propertyOffset_label = propertyCollector.prepare(string: entity.label)
        let propertyOffset_representativeAssetIdentifier = propertyCollector.prepare(string: entity.representativeAssetIdentifier)
        let propertyOffset_representativeHeadUUID = propertyCollector.prepare(string: entity.representativeHeadUUID)
        let propertyOffset_albumIdentifier = propertyCollector.prepare(string: entity.albumIdentifier)
        let propertyOffset_mergedEmbedding = propertyCollector.prepare(values: entity.mergedEmbedding)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(dataOffset: propertyOffset_label, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_representativeAssetIdentifier, at: 2 + 2 * 3)
        propertyCollector.collect(dataOffset: propertyOffset_representativeHeadUUID, at: 2 + 2 * 4)
        propertyCollector.collect(dataOffset: propertyOffset_albumIdentifier, at: 2 + 2 * 5)
        propertyCollector.collect(dataOffset: propertyOffset_mergedEmbedding, at: 2 + 2 * 6)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = CharacterEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.label = entityReader.read(at: 2 + 2 * 2)
        entity.representativeAssetIdentifier = entityReader.read(at: 2 + 2 * 3)
        entity.representativeHeadUUID = entityReader.read(at: 2 + 2 * 4)
        entity.albumIdentifier = entityReader.read(at: 2 + 2 * 5)
        entity.mergedEmbedding = entityReader.read(at: 2 + 2 * 6)

        return entity
    }
}



extension DetectedHeadEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = DetectedHeadEntity

    internal var _id: EntityId<DetectedHeadEntity> {
        return EntityId<DetectedHeadEntity>(self.id.value)
    }
}

extension DetectedHeadEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = DetectedHeadEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "DetectedHeadEntity", id: 3)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: DetectedHeadEntity.self, id: 3, uid: 7035356314660852480)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 2659769671157870080)
        try entityBuilder.addProperty(name: "uuid", type: PropertyType.string, flags: [.indexed, .indexHash, .unique], id: 2, uid: 7464347318710468352, indexId: 2, indexUid: 8457696040063685632)
        try entityBuilder.addProperty(name: "assetIdentifier", type: PropertyType.string, flags: [.indexed, .indexHash], id: 3, uid: 2770451513939311104, indexId: 3, indexUid: 2819409575670850560)
        try entityBuilder.addProperty(name: "minX", type: PropertyType.float, id: 4, uid: 8070637966663261184)
        try entityBuilder.addProperty(name: "minY", type: PropertyType.float, id: 5, uid: 4990289686789698048)
        try entityBuilder.addProperty(name: "maxX", type: PropertyType.float, id: 6, uid: 4794216568705092352)
        try entityBuilder.addProperty(name: "maxY", type: PropertyType.float, id: 7, uid: 504654748138939904)
        try entityBuilder.addProperty(name: "confidence", type: PropertyType.float, id: 8, uid: 7704096539642421760)
        try entityBuilder.addProperty(name: "embedding", type: PropertyType.floatVector, id: 9, uid: 5815177274545485568)
        try entityBuilder.addProperty(name: "characterID", type: PropertyType.long, flags: [.unsigned], id: 10, uid: 356222304180900608)
        try entityBuilder.addProperty(name: "unresolvedGroupUUID", type: PropertyType.string, id: 11, uid: 5970557006906478336)

        try entityBuilder.lastProperty(id: 11, uid: 5970557006906478336)
    }
}

extension DetectedHeadEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.id == myId }
    internal static var id: Property<DetectedHeadEntity, Id, Id> { return Property<DetectedHeadEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.uuid.startsWith("X") }
    internal static var uuid: Property<DetectedHeadEntity, String, Void> { return Property<DetectedHeadEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.assetIdentifier.startsWith("X") }
    internal static var assetIdentifier: Property<DetectedHeadEntity, String, Void> { return Property<DetectedHeadEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.minX > 1234 }
    internal static var minX: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.minY > 1234 }
    internal static var minY: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.maxX > 1234 }
    internal static var maxX: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 6, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.maxY > 1234 }
    internal static var maxY: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 7, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.confidence > 1234 }
    internal static var confidence: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 8, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.embedding.isGreaterThan(value) }
    internal static var embedding: Property<DetectedHeadEntity, FloatArrayPropertyType, Void> { return Property<DetectedHeadEntity, FloatArrayPropertyType, Void>(propertyId: 9, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.characterID > 1234 }
    internal static var characterID: Property<DetectedHeadEntity, UInt64, Void> { return Property<DetectedHeadEntity, UInt64, Void>(propertyId: 10, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DetectedHeadEntity.unresolvedGroupUUID.startsWith("X") }
    internal static var unresolvedGroupUUID: Property<DetectedHeadEntity, String?, Void> { return Property<DetectedHeadEntity, String?, Void>(propertyId: 11, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == DetectedHeadEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<DetectedHeadEntity, Id, Id> { return Property<DetectedHeadEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .uuid.startsWith("X") }

    internal static var uuid: Property<DetectedHeadEntity, String, Void> { return Property<DetectedHeadEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .assetIdentifier.startsWith("X") }

    internal static var assetIdentifier: Property<DetectedHeadEntity, String, Void> { return Property<DetectedHeadEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .minX > 1234 }

    internal static var minX: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .minY > 1234 }

    internal static var minY: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .maxX > 1234 }

    internal static var maxX: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 6, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .maxY > 1234 }

    internal static var maxY: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 7, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .confidence > 1234 }

    internal static var confidence: Property<DetectedHeadEntity, Float, Void> { return Property<DetectedHeadEntity, Float, Void>(propertyId: 8, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .embedding.isNotNil() }

    internal static var embedding: Property<DetectedHeadEntity, FloatArrayPropertyType, Void> { return Property<DetectedHeadEntity, FloatArrayPropertyType, Void>(propertyId: 9, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .characterID > 1234 }

    internal static var characterID: Property<DetectedHeadEntity, UInt64, Void> { return Property<DetectedHeadEntity, UInt64, Void>(propertyId: 10, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .unresolvedGroupUUID.startsWith("X") }

    internal static var unresolvedGroupUUID: Property<DetectedHeadEntity, String?, Void> { return Property<DetectedHeadEntity, String?, Void>(propertyId: 11, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `DetectedHeadEntity.EntityBindingType`.
internal final class DetectedHeadEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = DetectedHeadEntity
    internal typealias IdType = Id

    internal required init() {}

    internal func generatorBindingVersion() -> Int { 1 }

    internal func setEntityIdUnlessStruct(of entity: EntityType, to entityId: ObjectBox.Id) {
        entity.__setId(identifier: entityId)
    }

    internal func entityId(of entity: EntityType) -> ObjectBox.Id {
        return entity.id.value
    }

    internal func collect(fromEntity entity: EntityType, id: ObjectBox.Id,
                                  propertyCollector: ObjectBox.FlatBufferBuilder, store: ObjectBox.Store) throws {
        let propertyOffset_uuid = propertyCollector.prepare(string: entity.uuid)
        let propertyOffset_assetIdentifier = propertyCollector.prepare(string: entity.assetIdentifier)
        let propertyOffset_embedding = propertyCollector.prepare(values: entity.embedding)
        let propertyOffset_unresolvedGroupUUID = propertyCollector.prepare(string: entity.unresolvedGroupUUID)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.minX, at: 2 + 2 * 4)
        propertyCollector.collect(entity.minY, at: 2 + 2 * 5)
        propertyCollector.collect(entity.maxX, at: 2 + 2 * 6)
        propertyCollector.collect(entity.maxY, at: 2 + 2 * 7)
        propertyCollector.collect(entity.confidence, at: 2 + 2 * 8)
        propertyCollector.collect(entity.characterID, at: 2 + 2 * 10)
        propertyCollector.collect(dataOffset: propertyOffset_uuid, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_assetIdentifier, at: 2 + 2 * 3)
        propertyCollector.collect(dataOffset: propertyOffset_embedding, at: 2 + 2 * 9)
        propertyCollector.collect(dataOffset: propertyOffset_unresolvedGroupUUID, at: 2 + 2 * 11)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = DetectedHeadEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.uuid = entityReader.read(at: 2 + 2 * 2)
        entity.assetIdentifier = entityReader.read(at: 2 + 2 * 3)
        entity.minX = entityReader.read(at: 2 + 2 * 4)
        entity.minY = entityReader.read(at: 2 + 2 * 5)
        entity.maxX = entityReader.read(at: 2 + 2 * 6)
        entity.maxY = entityReader.read(at: 2 + 2 * 7)
        entity.confidence = entityReader.read(at: 2 + 2 * 8)
        entity.embedding = entityReader.read(at: 2 + 2 * 9)
        entity.characterID = entityReader.read(at: 2 + 2 * 10)
        entity.unresolvedGroupUUID = entityReader.read(at: 2 + 2 * 11)

        return entity
    }
}



extension PhotoAssetEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = PhotoAssetEntity

    internal var _id: EntityId<PhotoAssetEntity> {
        return EntityId<PhotoAssetEntity>(self.id.value)
    }
}

extension PhotoAssetEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = PhotoAssetEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "PhotoAssetEntity", id: 4)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: PhotoAssetEntity.self, id: 4, uid: 3342359745228515584)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 1630866823783245824)
        try entityBuilder.addProperty(name: "assetIdentifier", type: PropertyType.string, flags: [.indexed, .indexHash, .unique], id: 2, uid: 6561776256409043712, indexId: 4, indexUid: 2036568966353907200)
        try entityBuilder.addProperty(name: "modificationTimestamp", type: PropertyType.double, id: 3, uid: 1036792882709910528)
        try entityBuilder.addProperty(name: "stateRaw", type: PropertyType.long, id: 4, uid: 5798985905755289856)
        try entityBuilder.addProperty(name: "errorMessage", type: PropertyType.string, id: 5, uid: 3892232438940848640)
        try entityBuilder.addProperty(name: "modelVersion", type: PropertyType.string, id: 6, uid: 3397567764975729920)

        try entityBuilder.lastProperty(id: 6, uid: 3397567764975729920)
    }
}

extension PhotoAssetEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.id == myId }
    internal static var id: Property<PhotoAssetEntity, Id, Id> { return Property<PhotoAssetEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.assetIdentifier.startsWith("X") }
    internal static var assetIdentifier: Property<PhotoAssetEntity, String, Void> { return Property<PhotoAssetEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.modificationTimestamp > 1234 }
    internal static var modificationTimestamp: Property<PhotoAssetEntity, Double, Void> { return Property<PhotoAssetEntity, Double, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.stateRaw > 1234 }
    internal static var stateRaw: Property<PhotoAssetEntity, Int, Void> { return Property<PhotoAssetEntity, Int, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.errorMessage.startsWith("X") }
    internal static var errorMessage: Property<PhotoAssetEntity, String?, Void> { return Property<PhotoAssetEntity, String?, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoAssetEntity.modelVersion.startsWith("X") }
    internal static var modelVersion: Property<PhotoAssetEntity, String, Void> { return Property<PhotoAssetEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == PhotoAssetEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<PhotoAssetEntity, Id, Id> { return Property<PhotoAssetEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .assetIdentifier.startsWith("X") }

    internal static var assetIdentifier: Property<PhotoAssetEntity, String, Void> { return Property<PhotoAssetEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .modificationTimestamp > 1234 }

    internal static var modificationTimestamp: Property<PhotoAssetEntity, Double, Void> { return Property<PhotoAssetEntity, Double, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .stateRaw > 1234 }

    internal static var stateRaw: Property<PhotoAssetEntity, Int, Void> { return Property<PhotoAssetEntity, Int, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .errorMessage.startsWith("X") }

    internal static var errorMessage: Property<PhotoAssetEntity, String?, Void> { return Property<PhotoAssetEntity, String?, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .modelVersion.startsWith("X") }

    internal static var modelVersion: Property<PhotoAssetEntity, String, Void> { return Property<PhotoAssetEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `PhotoAssetEntity.EntityBindingType`.
internal final class PhotoAssetEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = PhotoAssetEntity
    internal typealias IdType = Id

    internal required init() {}

    internal func generatorBindingVersion() -> Int { 1 }

    internal func setEntityIdUnlessStruct(of entity: EntityType, to entityId: ObjectBox.Id) {
        entity.__setId(identifier: entityId)
    }

    internal func entityId(of entity: EntityType) -> ObjectBox.Id {
        return entity.id.value
    }

    internal func collect(fromEntity entity: EntityType, id: ObjectBox.Id,
                                  propertyCollector: ObjectBox.FlatBufferBuilder, store: ObjectBox.Store) throws {
        let propertyOffset_assetIdentifier = propertyCollector.prepare(string: entity.assetIdentifier)
        let propertyOffset_errorMessage = propertyCollector.prepare(string: entity.errorMessage)
        let propertyOffset_modelVersion = propertyCollector.prepare(string: entity.modelVersion)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.modificationTimestamp, at: 2 + 2 * 3)
        propertyCollector.collect(entity.stateRaw, at: 2 + 2 * 4)
        propertyCollector.collect(dataOffset: propertyOffset_assetIdentifier, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_errorMessage, at: 2 + 2 * 5)
        propertyCollector.collect(dataOffset: propertyOffset_modelVersion, at: 2 + 2 * 6)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = PhotoAssetEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.assetIdentifier = entityReader.read(at: 2 + 2 * 2)
        entity.modificationTimestamp = entityReader.read(at: 2 + 2 * 3)
        entity.stateRaw = entityReader.read(at: 2 + 2 * 4)
        entity.errorMessage = entityReader.read(at: 2 + 2 * 5)
        entity.modelVersion = entityReader.read(at: 2 + 2 * 6)

        return entity
    }
}


/// Helper function that allows calling Enum(rawValue: value) with a nil value, which will return nil.
fileprivate func optConstruct<T: RawRepresentable>(_ type: T.Type, rawValue: T.RawValue?) -> T? {
    guard let rawValue = rawValue else { return nil }
    return T(rawValue: rawValue)
}

// MARK: - Store setup

fileprivate func cModel() throws -> OpaquePointer {
    let modelBuilder = try ObjectBox.ModelBuilder()
    try AnalysisRunEntity.buildEntity(modelBuilder: modelBuilder)
    try CharacterEntity.buildEntity(modelBuilder: modelBuilder)
    try DetectedHeadEntity.buildEntity(modelBuilder: modelBuilder)
    try PhotoAssetEntity.buildEntity(modelBuilder: modelBuilder)
    modelBuilder.lastEntity(id: 4, uid: 3342359745228515584)
    modelBuilder.lastIndex(id: 4, uid: 2036568966353907200)
    return modelBuilder.finish()
}

extension ObjectBox.Store {
    /// A store with a fully configured model. Created by the code generator with your model's metadata in place.
    ///
    /// # In-memory database
    /// To use a file-less in-memory database, instead of a directory path pass `memory:` 
    /// together with an identifier string:
    /// ```swift
    /// let inMemoryStore = try Store(directoryPath: "memory:test-db")
    /// ```
    ///
    /// - Parameters:
    ///   - directoryPath: The directory path in which ObjectBox places its database files for this store,
    ///     or to use an in-memory database `memory:<identifier>`.
    ///   - maxDbSizeInKByte: Limit of on-disk space for the database files. Default is `1024 * 1024` (1 GiB).
    ///   - fileMode: UNIX-style bit mask used for the database files; default is `0o644`.
    ///     Note: directories become searchable if the "read" or "write" permission is set (e.g. 0640 becomes 0750).
    ///   - maxReaders: The maximum number of readers.
    ///     "Readers" are a finite resource for which we need to define a maximum number upfront.
    ///     The default value is enough for most apps and usually you can ignore it completely.
    ///     However, if you get the maxReadersExceeded error, you should verify your
    ///     threading. For each thread, ObjectBox uses multiple readers. Their number (per thread) depends
    ///     on number of types, relations, and usage patterns. Thus, if you are working with many threads
    ///     (e.g. in a server-like scenario), it can make sense to increase the maximum number of readers.
    ///     Note: The internal default is currently around 120. So when hitting this limit, try values around 200-500.
    ///   - readOnly: Opens the database in read-only mode, i.e. not allowing write transactions.
    ///
    /// - important: This initializer is created by the code generator. If you only see the internal `init(model:...)`
    ///              initializer, trigger code generation by building your project.
    internal convenience init(directoryPath: String, maxDbSizeInKByte: UInt64 = 1024 * 1024,
                            fileMode: UInt32 = 0o644, maxReaders: UInt32 = 0, readOnly: Bool = false) throws {
        try self.init(
            model: try cModel(),
            directory: directoryPath,
            maxDbSizeInKByte: maxDbSizeInKByte,
            fileMode: fileMode,
            maxReaders: maxReaders,
            readOnly: readOnly)
    }
}

// swiftlint:enable all
