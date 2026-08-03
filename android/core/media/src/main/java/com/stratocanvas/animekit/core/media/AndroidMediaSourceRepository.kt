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
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import java.io.FileNotFoundException
import java.io.InputStream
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
        val metadata = resolver.query(
            uri,
            pickerProjection(Build.VERSION.SDK_INT),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.toPickerMetadata() else PickerMetadata()
        } ?: PickerMetadata()
        return PickerAssetResolver.resolve(
            contentUri = contentUri,
            metadata = metadata,
            fallbackMimeType = resolver.getType(uri),
            nowMillis = clock.millis(),
            directIdentity = directMediaStoreIdentity(uri),
            findLocalMediaStoreIdentity = ::findMediaStoreIdentityByDataPath,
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

    private fun directMediaStoreIdentity(uri: Uri): MediaStoreIdentity? {
        if (DocumentsContract.isDocumentUri(applicationContext, uri) &&
            uri.authority == MEDIA_DOCUMENTS_AUTHORITY
        ) {
            val parts = DocumentsContract.getDocumentId(uri).split(':', limit = 2)
            val id = parts.getOrNull(1)?.toLongOrNull() ?: return null
            return MediaStoreIdentity(EXTERNAL_VOLUME, id)
        }
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        if (uri.authority != MediaStore.AUTHORITY) return null
        val volume = uri.pathSegments.firstOrNull()
            ?.takeUnless { segment -> segment in PICKER_PATH_PREFIXES }
            ?: return null
        val id = uri.lastPathSegment?.toLongOrNull() ?: return null
        return MediaStoreIdentity(volume, id)
    }

    private fun findMediaStoreIdentityByDataPath(dataPath: String): MediaStoreIdentity? {
        for ((volume, collection) in mediaStoreCollections()) {
            val mediaStoreId = resolver.query(
                collection,
                MEDIA_ID_PROJECTION,
                "${MediaStore.MediaColumns.DATA} = ?",
                arrayOf(dataPath),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getLong(cursor.requireColumn(MediaStore.MediaColumns._ID))
                } else {
                    null
                }
            }
            if (mediaStoreId != null) return MediaStoreIdentity(volume, mediaStoreId)
        }
        return null
    }

    private fun Cursor.toPickerMetadata(): PickerMetadata = PickerMetadata(
        dataPath = optionalString(PickerColumnNames.DATA),
        displayName = optionalString(PickerColumnNames.DISPLAY_NAME),
        mimeType = optionalString(PickerColumnNames.MIME_TYPE),
        width = optionalInt(PickerColumnNames.WIDTH),
        height = optionalInt(PickerColumnNames.HEIGHT),
        sizeBytes = optionalLong(PickerColumnNames.SIZE),
        dateTakenMillis = optionalLong(PickerColumnNames.DATE_TAKEN),
    )

    private companion object {
        const val MEDIA_DOCUMENTS_AUTHORITY = "com.android.providers.media.documents"
        const val EXTERNAL_VOLUME = "external"
        const val MILLIS_PER_SECOND = 1_000L
        val PICKER_PATH_PREFIXES = setOf("picker", "picker_get_content")

        val MEDIA_ID_PROJECTION = arrayOf(MediaStore.MediaColumns._ID)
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

internal fun pickerProjection(sdkInt: Int): Array<String> = buildList {
    add(PickerColumnNames.DATA)
    add(PickerColumnNames.DISPLAY_NAME)
    add(PickerColumnNames.MIME_TYPE)
    add(PickerColumnNames.SIZE)
    add(PickerColumnNames.DATE_TAKEN)
    if (sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        add(PickerColumnNames.WIDTH)
        add(PickerColumnNames.HEIGHT)
    }
}.toTypedArray()

internal object PickerColumnNames {
    const val DATA = "_data"
    const val DISPLAY_NAME = "_display_name"
    const val MIME_TYPE = "mime_type"
    const val SIZE = "_size"
    const val DATE_TAKEN = "datetaken"
    const val WIDTH = "width"
    const val HEIGHT = "height"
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
