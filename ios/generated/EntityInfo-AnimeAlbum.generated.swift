// Generated using the ObjectBox Swift Generator — https://objectbox.io
// DO NOT EDIT

// swiftlint:disable all
import ObjectBox
import Foundation

// MARK: - Entity metadata

extension CharacterEntity: ObjectBox.Entity {}
extension DetectedHeadEntity: ObjectBox.Entity {}
extension DuplicateImageEntity: ObjectBox.Entity {}
extension DuplicateImageHashEntity: ObjectBox.Entity {}
extension PhotoAssetEntity: ObjectBox.Entity {}
extension PhotoSyncCursorEntity: ObjectBox.Entity {}
extension UnresolvedClusterEntity: ObjectBox.Entity {}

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



extension DuplicateImageEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = DuplicateImageEntity

    internal var _id: EntityId<DuplicateImageEntity> {
        return EntityId<DuplicateImageEntity>(self.id.value)
    }
}

extension DuplicateImageEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = DuplicateImageEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "DuplicateImageEntity", id: 6)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: DuplicateImageEntity.self, id: 6, uid: 5211606724952555008)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 4080461616295325696)
        try entityBuilder.addProperty(name: "groupIdentifier", type: PropertyType.string, flags: [.indexed, .indexHash], id: 2, uid: 7683638480617954560, indexId: 5, indexUid: 4236007415056881664)
        try entityBuilder.addProperty(name: "assetIdentifier", type: PropertyType.string, flags: [.indexed, .indexHash], id: 3, uid: 192948213064445952, indexId: 6, indexUid: 1858114511964298752)
        try entityBuilder.addProperty(name: "groupPosition", type: PropertyType.long, id: 4, uid: 5817273931871298048)
        try entityBuilder.addProperty(name: "assetPosition", type: PropertyType.long, id: 5, uid: 1632764362024370944)
        try entityBuilder.addProperty(name: "pixelWidth", type: PropertyType.long, id: 6, uid: 2632635713348377856)
        try entityBuilder.addProperty(name: "pixelHeight", type: PropertyType.long, id: 7, uid: 2677976846986726144)
        try entityBuilder.addProperty(name: "format", type: PropertyType.string, id: 8, uid: 609091914965959680)
        try entityBuilder.addProperty(name: "creationTimestamp", type: PropertyType.double, id: 9, uid: 6529516965462998016)
        try entityBuilder.addProperty(name: "hasCreationDate", type: PropertyType.bool, id: 12, uid: 241634876857201408)
        try entityBuilder.addProperty(name: "minimumSimilarity", type: PropertyType.float, id: 10, uid: 3035798828570986240)
        try entityBuilder.addProperty(name: "detectorVersion", type: PropertyType.string, id: 11, uid: 5403951658049056000)

        try entityBuilder.lastProperty(id: 12, uid: 241634876857201408)
    }
}

extension DuplicateImageEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.id == myId }
    internal static var id: Property<DuplicateImageEntity, Id, Id> { return Property<DuplicateImageEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.groupIdentifier.startsWith("X") }
    internal static var groupIdentifier: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.assetIdentifier.startsWith("X") }
    internal static var assetIdentifier: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.groupPosition > 1234 }
    internal static var groupPosition: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.assetPosition > 1234 }
    internal static var assetPosition: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.pixelWidth > 1234 }
    internal static var pixelWidth: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 6, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.pixelHeight > 1234 }
    internal static var pixelHeight: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.format.startsWith("X") }
    internal static var format: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 8, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.creationTimestamp > 1234 }
    internal static var creationTimestamp: Property<DuplicateImageEntity, Double, Void> { return Property<DuplicateImageEntity, Double, Void>(propertyId: 9, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.hasCreationDate == true }
    internal static var hasCreationDate: Property<DuplicateImageEntity, Bool, Void> { return Property<DuplicateImageEntity, Bool, Void>(propertyId: 12, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.minimumSimilarity > 1234 }
    internal static var minimumSimilarity: Property<DuplicateImageEntity, Float, Void> { return Property<DuplicateImageEntity, Float, Void>(propertyId: 10, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageEntity.detectorVersion.startsWith("X") }
    internal static var detectorVersion: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 11, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == DuplicateImageEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<DuplicateImageEntity, Id, Id> { return Property<DuplicateImageEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .groupIdentifier.startsWith("X") }

    internal static var groupIdentifier: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .assetIdentifier.startsWith("X") }

    internal static var assetIdentifier: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .groupPosition > 1234 }

    internal static var groupPosition: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .assetPosition > 1234 }

    internal static var assetPosition: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .pixelWidth > 1234 }

    internal static var pixelWidth: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 6, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .pixelHeight > 1234 }

    internal static var pixelHeight: Property<DuplicateImageEntity, Int, Void> { return Property<DuplicateImageEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .format.startsWith("X") }

    internal static var format: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 8, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .creationTimestamp > 1234 }

    internal static var creationTimestamp: Property<DuplicateImageEntity, Double, Void> { return Property<DuplicateImageEntity, Double, Void>(propertyId: 9, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hasCreationDate == true }

    internal static var hasCreationDate: Property<DuplicateImageEntity, Bool, Void> { return Property<DuplicateImageEntity, Bool, Void>(propertyId: 12, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .minimumSimilarity > 1234 }

    internal static var minimumSimilarity: Property<DuplicateImageEntity, Float, Void> { return Property<DuplicateImageEntity, Float, Void>(propertyId: 10, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .detectorVersion.startsWith("X") }

    internal static var detectorVersion: Property<DuplicateImageEntity, String, Void> { return Property<DuplicateImageEntity, String, Void>(propertyId: 11, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `DuplicateImageEntity.EntityBindingType`.
internal final class DuplicateImageEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = DuplicateImageEntity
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
        let propertyOffset_groupIdentifier = propertyCollector.prepare(string: entity.groupIdentifier)
        let propertyOffset_assetIdentifier = propertyCollector.prepare(string: entity.assetIdentifier)
        let propertyOffset_format = propertyCollector.prepare(string: entity.format)
        let propertyOffset_detectorVersion = propertyCollector.prepare(string: entity.detectorVersion)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.groupPosition, at: 2 + 2 * 4)
        propertyCollector.collect(entity.assetPosition, at: 2 + 2 * 5)
        propertyCollector.collect(entity.pixelWidth, at: 2 + 2 * 6)
        propertyCollector.collect(entity.pixelHeight, at: 2 + 2 * 7)
        propertyCollector.collect(entity.creationTimestamp, at: 2 + 2 * 9)
        propertyCollector.collect(entity.hasCreationDate, at: 2 + 2 * 12)
        propertyCollector.collect(entity.minimumSimilarity, at: 2 + 2 * 10)
        propertyCollector.collect(dataOffset: propertyOffset_groupIdentifier, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_assetIdentifier, at: 2 + 2 * 3)
        propertyCollector.collect(dataOffset: propertyOffset_format, at: 2 + 2 * 8)
        propertyCollector.collect(dataOffset: propertyOffset_detectorVersion, at: 2 + 2 * 11)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = DuplicateImageEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.groupIdentifier = entityReader.read(at: 2 + 2 * 2)
        entity.assetIdentifier = entityReader.read(at: 2 + 2 * 3)
        entity.groupPosition = entityReader.read(at: 2 + 2 * 4)
        entity.assetPosition = entityReader.read(at: 2 + 2 * 5)
        entity.pixelWidth = entityReader.read(at: 2 + 2 * 6)
        entity.pixelHeight = entityReader.read(at: 2 + 2 * 7)
        entity.format = entityReader.read(at: 2 + 2 * 8)
        entity.creationTimestamp = entityReader.read(at: 2 + 2 * 9)
        entity.hasCreationDate = entityReader.read(at: 2 + 2 * 12)
        entity.minimumSimilarity = entityReader.read(at: 2 + 2 * 10)
        entity.detectorVersion = entityReader.read(at: 2 + 2 * 11)

        return entity
    }
}



extension DuplicateImageHashEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = DuplicateImageHashEntity

    internal var _id: EntityId<DuplicateImageHashEntity> {
        return EntityId<DuplicateImageHashEntity>(self.id.value)
    }
}

extension DuplicateImageHashEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = DuplicateImageHashEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "DuplicateImageHashEntity", id: 7)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: DuplicateImageHashEntity.self, id: 7, uid: 5947552773603193088)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 7550172773866756864)
        try entityBuilder.addProperty(name: "assetIdentifier", type: PropertyType.string, flags: [.indexed, .indexHash, .unique], id: 2, uid: 8319750070942921472, indexId: 7, indexUid: 1967306110879287808)
        try entityBuilder.addProperty(name: "hashWord0", type: PropertyType.long, id: 3, uid: 6743666276033031168)
        try entityBuilder.addProperty(name: "hashWord1", type: PropertyType.long, id: 4, uid: 1700419787417812992)
        try entityBuilder.addProperty(name: "hashWord2", type: PropertyType.long, id: 5, uid: 2743466989679462912)
        try entityBuilder.addProperty(name: "hashWord3", type: PropertyType.long, id: 6, uid: 8957683185222491392)
        try entityBuilder.addProperty(name: "quality", type: PropertyType.long, id: 7, uid: 4440280498659279360)
        try entityBuilder.addProperty(name: "sourceModificationTimestamp", type: PropertyType.double, id: 8, uid: 8916360515115243520)
        try entityBuilder.addProperty(name: "hasSourceModificationDate", type: PropertyType.bool, id: 9, uid: 4183618716813840896)
        try entityBuilder.addProperty(name: "detectorVersion", type: PropertyType.string, id: 10, uid: 8351110504077302016)

        try entityBuilder.lastProperty(id: 10, uid: 8351110504077302016)
    }
}

extension DuplicateImageHashEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.id == myId }
    internal static var id: Property<DuplicateImageHashEntity, Id, Id> { return Property<DuplicateImageHashEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.assetIdentifier.startsWith("X") }
    internal static var assetIdentifier: Property<DuplicateImageHashEntity, String, Void> { return Property<DuplicateImageHashEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.hashWord0 > 1234 }
    internal static var hashWord0: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.hashWord1 > 1234 }
    internal static var hashWord1: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.hashWord2 > 1234 }
    internal static var hashWord2: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.hashWord3 > 1234 }
    internal static var hashWord3: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 6, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.quality > 1234 }
    internal static var quality: Property<DuplicateImageHashEntity, Int, Void> { return Property<DuplicateImageHashEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.sourceModificationTimestamp > 1234 }
    internal static var sourceModificationTimestamp: Property<DuplicateImageHashEntity, Double, Void> { return Property<DuplicateImageHashEntity, Double, Void>(propertyId: 8, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.hasSourceModificationDate == true }
    internal static var hasSourceModificationDate: Property<DuplicateImageHashEntity, Bool, Void> { return Property<DuplicateImageHashEntity, Bool, Void>(propertyId: 9, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { DuplicateImageHashEntity.detectorVersion.startsWith("X") }
    internal static var detectorVersion: Property<DuplicateImageHashEntity, String, Void> { return Property<DuplicateImageHashEntity, String, Void>(propertyId: 10, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == DuplicateImageHashEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<DuplicateImageHashEntity, Id, Id> { return Property<DuplicateImageHashEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .assetIdentifier.startsWith("X") }

    internal static var assetIdentifier: Property<DuplicateImageHashEntity, String, Void> { return Property<DuplicateImageHashEntity, String, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hashWord0 > 1234 }

    internal static var hashWord0: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hashWord1 > 1234 }

    internal static var hashWord1: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hashWord2 > 1234 }

    internal static var hashWord2: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hashWord3 > 1234 }

    internal static var hashWord3: Property<DuplicateImageHashEntity, Int64, Void> { return Property<DuplicateImageHashEntity, Int64, Void>(propertyId: 6, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .quality > 1234 }

    internal static var quality: Property<DuplicateImageHashEntity, Int, Void> { return Property<DuplicateImageHashEntity, Int, Void>(propertyId: 7, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .sourceModificationTimestamp > 1234 }

    internal static var sourceModificationTimestamp: Property<DuplicateImageHashEntity, Double, Void> { return Property<DuplicateImageHashEntity, Double, Void>(propertyId: 8, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .hasSourceModificationDate == true }

    internal static var hasSourceModificationDate: Property<DuplicateImageHashEntity, Bool, Void> { return Property<DuplicateImageHashEntity, Bool, Void>(propertyId: 9, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .detectorVersion.startsWith("X") }

    internal static var detectorVersion: Property<DuplicateImageHashEntity, String, Void> { return Property<DuplicateImageHashEntity, String, Void>(propertyId: 10, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `DuplicateImageHashEntity.EntityBindingType`.
internal final class DuplicateImageHashEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = DuplicateImageHashEntity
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
        let propertyOffset_detectorVersion = propertyCollector.prepare(string: entity.detectorVersion)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.hashWord0, at: 2 + 2 * 3)
        propertyCollector.collect(entity.hashWord1, at: 2 + 2 * 4)
        propertyCollector.collect(entity.hashWord2, at: 2 + 2 * 5)
        propertyCollector.collect(entity.hashWord3, at: 2 + 2 * 6)
        propertyCollector.collect(entity.quality, at: 2 + 2 * 7)
        propertyCollector.collect(entity.sourceModificationTimestamp, at: 2 + 2 * 8)
        propertyCollector.collect(entity.hasSourceModificationDate, at: 2 + 2 * 9)
        propertyCollector.collect(dataOffset: propertyOffset_assetIdentifier, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_detectorVersion, at: 2 + 2 * 10)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = DuplicateImageHashEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.assetIdentifier = entityReader.read(at: 2 + 2 * 2)
        entity.hashWord0 = entityReader.read(at: 2 + 2 * 3)
        entity.hashWord1 = entityReader.read(at: 2 + 2 * 4)
        entity.hashWord2 = entityReader.read(at: 2 + 2 * 5)
        entity.hashWord3 = entityReader.read(at: 2 + 2 * 6)
        entity.quality = entityReader.read(at: 2 + 2 * 7)
        entity.sourceModificationTimestamp = entityReader.read(at: 2 + 2 * 8)
        entity.hasSourceModificationDate = entityReader.read(at: 2 + 2 * 9)
        entity.detectorVersion = entityReader.read(at: 2 + 2 * 10)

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



extension PhotoSyncCursorEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = PhotoSyncCursorEntity

    internal var _id: EntityId<PhotoSyncCursorEntity> {
        return EntityId<PhotoSyncCursorEntity>(self.id.value)
    }
}

extension PhotoSyncCursorEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = PhotoSyncCursorEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "PhotoSyncCursorEntity", id: 5)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: PhotoSyncCursorEntity.self, id: 5, uid: 5288208487234578176)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 7045038513213656320)
        try entityBuilder.addProperty(name: "creationTimestamp", type: PropertyType.double, id: 2, uid: 4018937681590395904)
        try entityBuilder.addProperty(name: "processedIdentifiersAtTimestamp", type: PropertyType.string, id: 3, uid: 2941315741363112448)

        try entityBuilder.lastProperty(id: 3, uid: 2941315741363112448)
    }
}

extension PhotoSyncCursorEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoSyncCursorEntity.id == myId }
    internal static var id: Property<PhotoSyncCursorEntity, Id, Id> { return Property<PhotoSyncCursorEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoSyncCursorEntity.creationTimestamp > 1234 }
    internal static var creationTimestamp: Property<PhotoSyncCursorEntity, Double, Void> { return Property<PhotoSyncCursorEntity, Double, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { PhotoSyncCursorEntity.processedIdentifiersAtTimestamp.startsWith("X") }
    internal static var processedIdentifiersAtTimestamp: Property<PhotoSyncCursorEntity, String?, Void> { return Property<PhotoSyncCursorEntity, String?, Void>(propertyId: 3, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == PhotoSyncCursorEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<PhotoSyncCursorEntity, Id, Id> { return Property<PhotoSyncCursorEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .creationTimestamp > 1234 }

    internal static var creationTimestamp: Property<PhotoSyncCursorEntity, Double, Void> { return Property<PhotoSyncCursorEntity, Double, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .processedIdentifiersAtTimestamp.startsWith("X") }

    internal static var processedIdentifiersAtTimestamp: Property<PhotoSyncCursorEntity, String?, Void> { return Property<PhotoSyncCursorEntity, String?, Void>(propertyId: 3, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `PhotoSyncCursorEntity.EntityBindingType`.
internal final class PhotoSyncCursorEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = PhotoSyncCursorEntity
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
        let propertyOffset_processedIdentifiersAtTimestamp = propertyCollector.prepare(string: entity.processedIdentifiersAtTimestamp)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.creationTimestamp, at: 2 + 2 * 2)
        propertyCollector.collect(dataOffset: propertyOffset_processedIdentifiersAtTimestamp, at: 2 + 2 * 3)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = PhotoSyncCursorEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.creationTimestamp = entityReader.read(at: 2 + 2 * 2)
        entity.processedIdentifiersAtTimestamp = entityReader.read(at: 2 + 2 * 3)

        return entity
    }
}



extension UnresolvedClusterEntity: ObjectBox.__EntityRelatable {
    internal typealias EntityType = UnresolvedClusterEntity

    internal var _id: EntityId<UnresolvedClusterEntity> {
        return EntityId<UnresolvedClusterEntity>(self.id.value)
    }
}

extension UnresolvedClusterEntity: ObjectBox.EntityInspectable {
    internal typealias EntityBindingType = UnresolvedClusterEntityBinding

    /// Generated metadata used by ObjectBox to persist the entity.
    internal static let entityInfo = ObjectBox.EntityInfo(name: "UnresolvedClusterEntity", id: 8)

    internal static let entityBinding = EntityBindingType()

    fileprivate static func buildEntity(modelBuilder: ObjectBox.ModelBuilder) throws {
        let entityBuilder = try modelBuilder.entityBuilder(for: UnresolvedClusterEntity.self, id: 8, uid: 7848344788211361792)
        try entityBuilder.addProperty(name: "id", type: PropertyType.long, flags: [.id], id: 1, uid: 2402547335432907264)
        try entityBuilder.addProperty(name: "clusterID", type: PropertyType.long, id: 2, uid: 5686513376735186432)
        try entityBuilder.addProperty(name: "position", type: PropertyType.long, id: 3, uid: 7494366795558905088)
        try entityBuilder.addProperty(name: "label", type: PropertyType.string, id: 4, uid: 5049892538521611776)
        try entityBuilder.addProperty(name: "headUUIDs", type: PropertyType.string, id: 5, uid: 1894476532501477376)
        try entityBuilder.addProperty(name: "representativeHeadUUID", type: PropertyType.string, id: 6, uid: 6357246603675053568)
        try entityBuilder.addProperty(name: "mergedEmbedding", type: PropertyType.floatVector, id: 7, uid: 4909826117593067008)
        try entityBuilder.addProperty(name: "matchedCharacterID", type: PropertyType.long, flags: [.unsigned], id: 8, uid: 1923163086287054592)
        try entityBuilder.addProperty(name: "matchPercentage", type: PropertyType.long, id: 9, uid: 8402398851358666496)
        try entityBuilder.addProperty(name: "persistenceVersion", type: PropertyType.string, id: 10, uid: 6020898525916843008)

        try entityBuilder.lastProperty(id: 10, uid: 6020898525916843008)
    }
}

extension UnresolvedClusterEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.id == myId }
    internal static var id: Property<UnresolvedClusterEntity, Id, Id> { return Property<UnresolvedClusterEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.clusterID > 1234 }
    internal static var clusterID: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 2, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.position > 1234 }
    internal static var position: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 3, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.label.startsWith("X") }
    internal static var label: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.headUUIDs.startsWith("X") }
    internal static var headUUIDs: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 5, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.representativeHeadUUID.startsWith("X") }
    internal static var representativeHeadUUID: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.mergedEmbedding.isGreaterThan(value) }
    internal static var mergedEmbedding: Property<UnresolvedClusterEntity, FloatArrayPropertyType, Void> { return Property<UnresolvedClusterEntity, FloatArrayPropertyType, Void>(propertyId: 7, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.matchedCharacterID > 1234 }
    internal static var matchedCharacterID: Property<UnresolvedClusterEntity, UInt64, Void> { return Property<UnresolvedClusterEntity, UInt64, Void>(propertyId: 8, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.matchPercentage > 1234 }
    internal static var matchPercentage: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 9, isPrimaryKey: false) }
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { UnresolvedClusterEntity.persistenceVersion.startsWith("X") }
    internal static var persistenceVersion: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 10, isPrimaryKey: false) }

    fileprivate func __setId(identifier: ObjectBox.Id) {
        self.id = Id(identifier)
    }
}

extension ObjectBox.Property where E == UnresolvedClusterEntity {
    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .id == myId }

    internal static var id: Property<UnresolvedClusterEntity, Id, Id> { return Property<UnresolvedClusterEntity, Id, Id>(propertyId: 1, isPrimaryKey: true) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .clusterID > 1234 }

    internal static var clusterID: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 2, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .position > 1234 }

    internal static var position: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 3, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .label.startsWith("X") }

    internal static var label: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 4, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .headUUIDs.startsWith("X") }

    internal static var headUUIDs: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 5, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .representativeHeadUUID.startsWith("X") }

    internal static var representativeHeadUUID: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 6, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .mergedEmbedding.isNotNil() }

    internal static var mergedEmbedding: Property<UnresolvedClusterEntity, FloatArrayPropertyType, Void> { return Property<UnresolvedClusterEntity, FloatArrayPropertyType, Void>(propertyId: 7, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .matchedCharacterID > 1234 }

    internal static var matchedCharacterID: Property<UnresolvedClusterEntity, UInt64, Void> { return Property<UnresolvedClusterEntity, UInt64, Void>(propertyId: 8, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .matchPercentage > 1234 }

    internal static var matchPercentage: Property<UnresolvedClusterEntity, Int, Void> { return Property<UnresolvedClusterEntity, Int, Void>(propertyId: 9, isPrimaryKey: false) }

    /// Generated entity property information.
    ///
    /// You may want to use this in queries to specify fetch conditions, for example:
    ///
    ///     box.query { .persistenceVersion.startsWith("X") }

    internal static var persistenceVersion: Property<UnresolvedClusterEntity, String, Void> { return Property<UnresolvedClusterEntity, String, Void>(propertyId: 10, isPrimaryKey: false) }

}


/// Generated service type to handle persisting and reading entity data. Exposed through `UnresolvedClusterEntity.EntityBindingType`.
internal final class UnresolvedClusterEntityBinding: ObjectBox.EntityBinding, Sendable {
    internal typealias EntityType = UnresolvedClusterEntity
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
        let propertyOffset_headUUIDs = propertyCollector.prepare(string: entity.headUUIDs)
        let propertyOffset_representativeHeadUUID = propertyCollector.prepare(string: entity.representativeHeadUUID)
        let propertyOffset_mergedEmbedding = propertyCollector.prepare(values: entity.mergedEmbedding)
        let propertyOffset_persistenceVersion = propertyCollector.prepare(string: entity.persistenceVersion)

        propertyCollector.collect(id, at: 2 + 2 * 1)
        propertyCollector.collect(entity.clusterID, at: 2 + 2 * 2)
        propertyCollector.collect(entity.position, at: 2 + 2 * 3)
        propertyCollector.collect(entity.matchedCharacterID, at: 2 + 2 * 8)
        propertyCollector.collect(entity.matchPercentage, at: 2 + 2 * 9)
        propertyCollector.collect(dataOffset: propertyOffset_label, at: 2 + 2 * 4)
        propertyCollector.collect(dataOffset: propertyOffset_headUUIDs, at: 2 + 2 * 5)
        propertyCollector.collect(dataOffset: propertyOffset_representativeHeadUUID, at: 2 + 2 * 6)
        propertyCollector.collect(dataOffset: propertyOffset_mergedEmbedding, at: 2 + 2 * 7)
        propertyCollector.collect(dataOffset: propertyOffset_persistenceVersion, at: 2 + 2 * 10)
    }

    internal func createEntity(entityReader: ObjectBox.FlatBufferReader, store: ObjectBox.Store) -> EntityType {
        let entity = UnresolvedClusterEntity()

        entity.id = entityReader.read(at: 2 + 2 * 1)
        entity.clusterID = entityReader.read(at: 2 + 2 * 2)
        entity.position = entityReader.read(at: 2 + 2 * 3)
        entity.label = entityReader.read(at: 2 + 2 * 4)
        entity.headUUIDs = entityReader.read(at: 2 + 2 * 5)
        entity.representativeHeadUUID = entityReader.read(at: 2 + 2 * 6)
        entity.mergedEmbedding = entityReader.read(at: 2 + 2 * 7)
        entity.matchedCharacterID = entityReader.read(at: 2 + 2 * 8)
        entity.matchPercentage = entityReader.read(at: 2 + 2 * 9)
        entity.persistenceVersion = entityReader.read(at: 2 + 2 * 10)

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
    try CharacterEntity.buildEntity(modelBuilder: modelBuilder)
    try DetectedHeadEntity.buildEntity(modelBuilder: modelBuilder)
    try DuplicateImageEntity.buildEntity(modelBuilder: modelBuilder)
    try DuplicateImageHashEntity.buildEntity(modelBuilder: modelBuilder)
    try PhotoAssetEntity.buildEntity(modelBuilder: modelBuilder)
    try PhotoSyncCursorEntity.buildEntity(modelBuilder: modelBuilder)
    try UnresolvedClusterEntity.buildEntity(modelBuilder: modelBuilder)
    modelBuilder.lastEntity(id: 8, uid: 7848344788211361792)
    modelBuilder.lastIndex(id: 7, uid: 1967306110879287808)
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
