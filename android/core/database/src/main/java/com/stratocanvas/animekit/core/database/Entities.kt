package com.stratocanvas.animekit.core.database

import io.objectbox.annotation.Entity
import io.objectbox.annotation.HnswIndex
import io.objectbox.annotation.Id
import io.objectbox.annotation.Index
import io.objectbox.annotation.Unique
import io.objectbox.annotation.VectorDistanceType

@Entity
internal data class PhotoAssetEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var assetIdentifier: String = "",
    @Unique var contentUri: String = "",
    @Index var mediaStoreVolume: String? = null,
    @Index var mediaStoreId: Long? = null,
    var originRaw: String = "",
    var displayName: String? = null,
    var mimeType: String? = null,
    var width: Int? = null,
    var height: Int? = null,
    var sizeBytes: Long? = null,
    @Index     var dateAddedMillis: Long = 0,
    var dateModifiedMillis: Long? = null,
    var creationTimeMillis: Long? = null,
    var processingStateRaw: String = "",
    @Index var availabilityRaw: String = "",
    var lastAnalysisRevision: String? = null,
    var lastAnalysisSourceModifiedMillis: Long? = null,
    @Index var analysisRunIdentifier: String? = null,
    var analysisFailureKindRaw: String? = null,
    var analysisFailureMessage: String? = null,
)

@Entity
internal data class DetectedHeadEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var uuid: String = "",
    @Index var assetIdentifier: String = "",
    @Index var characterId: Long = 0,
    var left: Float = 0f,
    var top: Float = 0f,
    var right: Float = 0f,
    var bottom: Float = 0f,
    var confidence: Float = 0f,
    var embedding: FloatArray? = null,
    var unresolvedGroupUuid: String? = null,
)

@Entity
internal data class CharacterEntity(
    @Id var id: Long = 0,
    var label: String = "",
    @Unique var normalizedName: String = "",
    var representativeAssetIdentifier: String = "",
    var representativeHeadUuid: String = "",
    var albumIdentifier: String? = null,
    @HnswIndex(
        dimensions = HNSW_EMBEDDING_DIMENSION,
        neighborsPerNode = 30,
        indexingSearchCount = 200,
        distanceType = VectorDistanceType.COSINE,
        vectorCacheHintSizeKB = 16_384,
    )
    var mergedEmbedding: FloatArray? = null,
    var createdAtMillis: Long = 0,
    var updatedAtMillis: Long = 0,
)

@Entity
internal data class SyncCursorEntity(
    @Id var objectBoxId: Long = 0,
    var timestampMillis: Long = 0,
    var processedIdentifiersAtTimestamp: String? = null,
)

@Entity
internal data class DuplicateHashEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var assetIdentifier: String = "",
    var pdqHash: ByteArray? = null,
    var quality: Int = 0,
    var hashPipelineVersion: String? = null,
    var sourceModifiedMillis: Long? = null,
)

@Entity
internal data class DuplicateGroupEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var membershipIdentifier: String = "",
    @Index var groupIdentifier: String = "",
    @Index var assetIdentifier: String = "",
    var isRecommendedKeeper: Boolean = false,
    var groupingVersion: String? = null,
    var minimumSimilarity: Float = 0f,
    var groupPosition: Int = 0,
    var assetPosition: Int = 0,
)

@Entity
internal data class DuplicateScanStateEntity(
    @Id var objectBoxId: Long = 0,
    var stateRaw: String = "Idle",
    var completed: Int = 0,
    var total: Int = 0,
)

@Entity
internal data class AnalysisRunEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var runIdentifier: String = "",
    @Index var stateRaw: String = "",
    var revision: String = "",
    var createdAtMillis: Long = 0,
    var startedAtMillis: Long? = null,
    var finishedAtMillis: Long? = null,
    var totalPhotos: Int = 0,
    var processedPhotos: Int = 0,
    var failedPhotos: Int = 0,
    var currentPhotoIdentifier: String? = null,
    var lastFailureKindRaw: String? = null,
    var lastError: String? = null,
    var affectedCharacterIdentifiers: String? = null,
)

@Entity
internal data class UnresolvedGroupEntity(
    @Id var objectBoxId: Long = 0,
    @Unique var groupIdentifier: String = "",
    var isManual: Boolean = false,
    var headUuids: String = "",
    var representativeHeadUuid: String = "",
    var mergedEmbedding: FloatArray? = null,
    var recommendedCharacterId: Long = 0,
    var matchPercentage: Int = 0,
    var hasRecommendation: Boolean = false,
    @Index var displayOrder: Int = 0,
)

internal const val EMBEDDING_DIMENSION = 768
private const val HNSW_EMBEDDING_DIMENSION = 768L
