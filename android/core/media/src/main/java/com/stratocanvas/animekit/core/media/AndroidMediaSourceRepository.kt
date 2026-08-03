package com.stratocanvas.animekit.core.media

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import java.io.FileNotFoundException
import java.io.InputStream
import java.security.MessageDigest
import java.time.Clock
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow

class AndroidMediaSourceRepository(
    context: Context,
    private val clock: Clock = Clock.systemUTC(),
) : MediaSourceRepository {
    private val applicationContext = context.applicationContext
    private val resolver = applicationContext.contentResolver

    override val changes: Flow<Unit> = callbackFlow {
        val observer = object : ContentObserver(null) {
            override fun onChange(selfChange: Boolean) {
                trySend(Unit)
            }
        }
        resolver.registerContentObserver(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            true,
            observer,
        )
        awaitClose { resolver.unregisterContentObserver(observer) }
    }

    override fun currentAccess(): PhotoLibraryAccess = PhotoPermissionPolicy.access(
        sdkInt = Build.VERSION.SDK_INT,
        hasPermission = ::hasPermission,
    )

    override fun permissionsForFullAccessRequest(): List<String> =
        PhotoPermissionPolicy.fullAccessRequestPermissions(Build.VERSION.SDK_INT)

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> {
        if (query.access == PhotoLibraryAccess.Denied) return emptyList()
        val origin = if (query.access == PhotoLibraryAccess.Partial) {
            PhotoOrigin.PartialSelection
        } else {
            PhotoOrigin.MediaStore
        }
        return mediaStoreCollections().flatMap { (volume, collection) ->
            queryCollection(
                volume = volume,
                collection = collection,
                origin = origin,
                cursor = if (query.access == PhotoLibraryAccess.Full) query.cursor else null,
            )
        }.sortedWith(compareBy(PhotoAsset::dateAddedMillis, PhotoAsset::id))
    }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset {
        val uri = Uri.parse(contentUri)
        val metadata = resolver.query(uri, null, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) PickerMetadata.from(cursor) else PickerMetadata()
        } ?: PickerMetadata()
        val identity = mediaStoreIdentity(uri, metadata.mediaStoreId, metadata.volumeName)
        val normalizedUri = identity?.let { contentUri } ?: uri.toString()
        return PhotoAsset(
            id = identity?.stableId ?: pickerStableId(uri),
            contentUri = normalizedUri,
            origin = PhotoOrigin.PhotoPicker,
            mediaStoreVolume = identity?.volume,
            mediaStoreId = identity?.id,
            displayName = metadata.displayName,
            mimeType = metadata.mimeType ?: resolver.getType(uri),
            width = metadata.width,
            height = metadata.height,
            sizeBytes = metadata.sizeBytes,
            dateAddedMillis = metadata.dateAddedMillis ?: clock.millis(),
            dateModifiedMillis = metadata.dateModifiedMillis,
        )
    }

    override fun persistPickerUriPermission(contentUri: String): Boolean = try {
        resolver.takePersistableUriPermission(
            Uri.parse(contentUri),
            Intent.FLAG_GRANT_READ_URI_PERMISSION,
        )
        true
    } catch (_: SecurityException) {
        false
    }

    override suspend fun availability(photo: PhotoAsset): PhotoAvailability = try {
        val descriptor = resolver.openAssetFileDescriptor(Uri.parse(photo.contentUri), "r")
            ?: return PhotoAvailability.Missing
        descriptor.close()
        PhotoAvailability.Available
    } catch (_: SecurityException) {
        PhotoAvailability.PermissionRevoked
    } catch (_: FileNotFoundException) {
        PhotoAvailability.Missing
    }

    override fun openOriginal(contentUri: String): InputStream =
        resolver.openInputStream(Uri.parse(contentUri))
            ?: throw FileNotFoundException(contentUri)

    private fun hasPermission(permission: String): Boolean =
        applicationContext.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun mediaStoreCollections(): List<Pair<String, Uri>> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.getExternalVolumeNames(applicationContext)
                .sorted()
                .map { volume -> volume to MediaStore.Images.Media.getContentUri(volume) }
        } else {
            listOf(EXTERNAL_VOLUME to MediaStore.Images.Media.EXTERNAL_CONTENT_URI)
        }

    private fun queryCollection(
        volume: String,
        collection: Uri,
        origin: PhotoOrigin,
        cursor: com.stratocanvas.animekit.core.domain.SyncCursor?,
    ): List<PhotoAsset> {
        val pathExclusion = MediaStorePathPolicy.exclusion(Build.VERSION.SDK_INT)
        val selection = buildList {
            add(pathExclusion.selection)
            if (cursor != null) add("${MediaStore.MediaColumns.DATE_ADDED} >= ?")
        }.joinToString(" AND ")
        val selectionArgs = buildList {
            add(pathExclusion.argument)
            if (cursor != null) add((cursor.timestampMillis / MILLIS_PER_SECOND).toString())
        }.toTypedArray()

        return resolver.query(
            collection,
            MEDIA_PROJECTION,
            selection,
            selectionArgs,
            "${MediaStore.MediaColumns.DATE_ADDED} ASC, ${MediaStore.MediaColumns._ID} ASC",
        )?.use { result ->
            buildList {
                while (result.moveToNext()) {
                    val asset = result.toPhotoAsset(volume, collection, origin)
                    if (cursor == null ||
                        asset.dateAddedMillis > cursor.timestampMillis ||
                        asset.id !in cursor.processedIdsAtTimestamp
                    ) {
                        add(asset)
                    }
                }
            }
        }.orEmpty()
    }

    private fun Cursor.toPhotoAsset(
        volume: String,
        collection: Uri,
        origin: PhotoOrigin,
    ): PhotoAsset {
        val mediaStoreId = getLong(requireColumn(MediaStore.MediaColumns._ID))
        return PhotoAsset(
            id = MediaStoreIdentity(volume, mediaStoreId).stableId,
            contentUri = ContentUris.withAppendedId(collection, mediaStoreId).toString(),
            origin = origin,
            mediaStoreVolume = volume,
            mediaStoreId = mediaStoreId,
            displayName = optionalString(MediaStore.MediaColumns.DISPLAY_NAME),
            mimeType = optionalString(MediaStore.MediaColumns.MIME_TYPE),
            width = optionalInt(MediaStore.MediaColumns.WIDTH),
            height = optionalInt(MediaStore.MediaColumns.HEIGHT),
            sizeBytes = optionalLong(MediaStore.MediaColumns.SIZE),
            dateAddedMillis = getLong(requireColumn(MediaStore.MediaColumns.DATE_ADDED)) *
                MILLIS_PER_SECOND,
            dateModifiedMillis = optionalLong(MediaStore.MediaColumns.DATE_MODIFIED)
                ?.times(MILLIS_PER_SECOND),
        )
    }

    private fun mediaStoreIdentity(
        uri: Uri,
        queriedId: Long?,
        queriedVolume: String?,
    ): MediaStoreIdentity? {
        if (DocumentsContract.isDocumentUri(applicationContext, uri) &&
            uri.authority == MEDIA_DOCUMENTS_AUTHORITY
        ) {
            val parts = DocumentsContract.getDocumentId(uri).split(':', limit = 2)
            val id = parts.getOrNull(1)?.toLongOrNull() ?: return null
            return MediaStoreIdentity(queriedVolume ?: EXTERNAL_VOLUME, id)
        }
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        if (uri.authority != MediaStore.AUTHORITY || queriedId == null) return null
        val pathVolume = uri.pathSegments.firstOrNull()
            ?.takeUnless { segment -> segment == PHOTO_PICKER_PATH_SEGMENT }
        val volume = queriedVolume ?: pathVolume ?: EXTERNAL_VOLUME
        return MediaStoreIdentity(volume, queriedId)
    }

    private fun pickerStableId(uri: Uri): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(uri.toString().toByteArray(Charsets.UTF_8))
            .joinToString("") { byte -> "%02x".format(byte) }
        return "picker:$digest"
    }

    private data class MediaStoreIdentity(val volume: String, val id: Long) {
        val stableId: String = "media:$volume:$id"
    }

    private data class PickerMetadata(
        val mediaStoreId: Long? = null,
        val volumeName: String? = null,
        val displayName: String? = null,
        val mimeType: String? = null,
        val width: Int? = null,
        val height: Int? = null,
        val sizeBytes: Long? = null,
        val dateAddedMillis: Long? = null,
        val dateModifiedMillis: Long? = null,
    ) {
        companion object {
            fun from(cursor: Cursor): PickerMetadata = PickerMetadata(
                mediaStoreId = cursor.optionalLong(MediaStore.MediaColumns._ID),
                volumeName = cursor.optionalString(VOLUME_NAME_COLUMN),
                displayName = cursor.optionalString(OpenableColumns.DISPLAY_NAME),
                mimeType = cursor.optionalString(MediaStore.MediaColumns.MIME_TYPE),
                width = cursor.optionalInt(MediaStore.MediaColumns.WIDTH),
                height = cursor.optionalInt(MediaStore.MediaColumns.HEIGHT),
                sizeBytes = cursor.optionalLong(OpenableColumns.SIZE),
                dateAddedMillis = cursor.optionalLong(MediaStore.MediaColumns.DATE_ADDED)
                    ?.times(MILLIS_PER_SECOND),
                dateModifiedMillis = cursor.optionalLong(MediaStore.MediaColumns.DATE_MODIFIED)
                    ?.times(MILLIS_PER_SECOND),
            )
        }
    }

    private companion object {
        const val MEDIA_DOCUMENTS_AUTHORITY = "com.android.providers.media.documents"
        const val EXTERNAL_VOLUME = "external"
        const val PHOTO_PICKER_PATH_SEGMENT = "picker"
        const val MILLIS_PER_SECOND = 1_000L
        const val VOLUME_NAME_COLUMN = "volume_name"

        val MEDIA_PROJECTION = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.MIME_TYPE,
            MediaStore.MediaColumns.WIDTH,
            MediaStore.MediaColumns.HEIGHT,
            MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.DATE_MODIFIED,
        )
    }
}

private fun Cursor.requireColumn(name: String): Int = getColumnIndex(name).also { index ->
    check(index >= 0) { "Missing MediaStore column: $name" }
}

private fun Cursor.optionalString(name: String): String? = getColumnIndex(name)
    .takeIf { it >= 0 && !isNull(it) }
    ?.let(::getString)

private fun Cursor.optionalLong(name: String): Long? = getColumnIndex(name)
    .takeIf { it >= 0 && !isNull(it) }
    ?.let(::getLong)

private fun Cursor.optionalInt(name: String): Int? = getColumnIndex(name)
    .takeIf { it >= 0 && !isNull(it) }
    ?.let(::getInt)
