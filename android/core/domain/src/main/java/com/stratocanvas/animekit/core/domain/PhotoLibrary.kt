package com.stratocanvas.animekit.core.domain

import java.io.InputStream
import kotlinx.coroutines.flow.Flow

enum class PhotoLibraryAccess {
    Full,
    Partial,
    Denied,
}

enum class PhotoAccessRequestState {
    NotRequested,
    DeniedCanAskAgain,
    DeniedPermanently,
}

enum class PhotoOrigin {
    MediaStore,
    PartialSelection,
    PhotoPicker,
}

enum class PhotoAvailability {
    Available,
    PermissionRevoked,
    Missing,
    PersistGrantFailed,
}

enum class PhotoProcessingState {
    Pending,
    Processing,
    Processed,
    Failed,
}

data class PhotoAsset(
    val id: String,
    val contentUri: String,
    val origin: PhotoOrigin,
    val mediaStoreVolume: String?,
    val mediaStoreId: Long?,
    val displayName: String?,
    val mimeType: String?,
    val width: Int?,
    val height: Int?,
    val sizeBytes: Long?,
    val dateAddedMillis: Long,
    val dateModifiedMillis: Long?,
    val creationTimeMillis: Long? = null,
    val processingState: PhotoProcessingState = PhotoProcessingState.Pending,
    val availability: PhotoAvailability = PhotoAvailability.Available,
    val analysisRunId: String? = null,
)

data class DetectedHead(
    val id: String,
    val photoId: String,
    val characterId: Long?,
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val confidence: Float,
    val embedding: List<Float>,
    val unresolvedGroupId: String? = null,
)

data class SyncCursor(
    val timestampMillis: Long,
    val processedIdsAtTimestamp: Set<String>,
) {
    fun advancedThrough(photos: List<PhotoAsset>): SyncCursor {
        val newestTimestamp = photos.maxOfOrNull(PhotoAsset::dateAddedMillis)
            ?: return this
        if (newestTimestamp < timestampMillis) return this

        val idsAtNewestTimestamp = photos
            .asSequence()
            .filter { it.dateAddedMillis == newestTimestamp }
            .map(PhotoAsset::id)
            .toSet()
        return if (newestTimestamp == timestampMillis) {
            copy(processedIdsAtTimestamp = processedIdsAtTimestamp + idsAtNewestTimestamp)
        } else {
            SyncCursor(newestTimestamp, idsAtNewestTimestamp)
        }
    }
}

data class LibrarySnapshot(
    val photos: List<PhotoAsset>,
    val syncCursor: SyncCursor?,
)

interface AnimeKitRepository {
    val photos: Flow<List<PhotoAsset>>

    suspend fun snapshot(): LibrarySnapshot

    suspend fun findByMediaStoreIdentity(volume: String, mediaStoreId: Long): PhotoAsset?

    suspend fun findByContentUri(contentUri: String): PhotoAsset?

    suspend fun initializeSyncCursor(cursor: SyncCursor): Boolean

    suspend fun upsertPhotos(photos: List<PhotoAsset>)

    suspend fun upsertPhotosAndAdvanceCursor(photos: List<PhotoAsset>, cursor: SyncCursor)

    suspend fun replacePhotoAnalysis(
        photoId: String,
        processingState: PhotoProcessingState,
        heads: List<DetectedHead>,
    )

    suspend fun updateAvailability(updates: Map<String, PhotoAvailability>)
}

data class MediaStoreQuery(
    val access: PhotoLibraryAccess,
    val cursor: SyncCursor?,
)

interface MediaSourceRepository {
    val changes: Flow<Unit>

    fun currentAccess(): PhotoLibraryAccess

    fun permissionsForFullAccessRequest(): List<String>

    suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset>

    suspend fun resolvePickerUri(contentUri: String): PhotoAsset

    fun persistPickerUriPermission(contentUri: String): Boolean

    fun openOriginal(contentUri: String): InputStream
}
