package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import java.net.URI
import java.security.MessageDigest

internal data class MediaStoreIdentity(
    val volume: String,
    val id: Long,
) {
    val stableId: String = "media:$volume:$id"
}

internal data class PickerMetadata(
    val dataPath: String? = null,
    val displayName: String? = null,
    val mimeType: String? = null,
    val width: Int? = null,
    val height: Int? = null,
    val sizeBytes: Long? = null,
    val dateTakenMillis: Long? = null,
)

internal object PickerAssetResolver {
    fun isLocalPickerUri(contentUri: String): Boolean =
        pickerProviderAuthority(contentUri) == LOCAL_PROVIDER_AUTHORITY

    fun resolve(
        contentUri: String,
        metadata: PickerMetadata,
        fallbackMimeType: String?,
        nowMillis: Long,
        directIdentity: MediaStoreIdentity? = null,
        findLocalMediaStoreIdentity: (mediaStoreId: Long) -> MediaStoreIdentity? = { null },
    ): PhotoAsset {
        val localIdentity = if (isLocalPickerUri(contentUri)) {
            metadata.dataPath
                ?.pickerMediaStoreId()
                ?.let(findLocalMediaStoreIdentity)
        } else {
            null
        }
        val identity = directIdentity ?: localIdentity
        return PhotoAsset(
            id = identity?.stableId ?: pickerStableId(contentUri),
            contentUri = contentUri,
            origin = PhotoOrigin.PhotoPicker,
            mediaStoreVolume = identity?.volume,
            mediaStoreId = identity?.id,
            displayName = metadata.displayName,
            mimeType = metadata.mimeType ?: fallbackMimeType,
            width = metadata.width,
            height = metadata.height,
            sizeBytes = metadata.sizeBytes,
            dateAddedMillis = metadata.dateTakenMillis?.takeIf { taken -> taken > 0 } ?: nowMillis,
            dateModifiedMillis = null,
            creationTimeMillis = metadata.dateTakenMillis?.takeIf { taken -> taken > 0 },
        )
    }

    private fun String.pickerMediaStoreId(): Long? {
        val segments = split('/').filter(String::isNotEmpty)
        val transformIndex = segments.indexOf(PICKER_TRANSFORM_DIRECTORY)
        val pickerSegments = if (transformIndex >= 0) segments.drop(transformIndex) else emptyList()
        if (pickerSegments.size != PICKER_DATA_PATH_SEGMENT_COUNT ||
            pickerSegments[1] != SYNTHETIC_DIRECTORY ||
            pickerSegments[2] !in PICKER_PATH_PREFIXES ||
            pickerSegments[4] != LOCAL_PROVIDER_AUTHORITY ||
            pickerSegments[5] != MEDIA_PATH_SEGMENT
        ) {
            return null
        }
        return pickerSegments.last().substringBeforeLast('.').toLongOrNull()
    }

    private fun pickerProviderAuthority(contentUri: String): String? {
        val uri = runCatching { URI(contentUri) }.getOrNull() ?: return null
        if (uri.scheme != CONTENT_SCHEME || uri.authority != MEDIA_AUTHORITY) return null
        val segments = uri.path.orEmpty().split('/').filter(String::isNotEmpty)
        if (segments.size < PICKER_URI_SEGMENT_COUNT) return null
        if (segments[0] !in PICKER_PATH_PREFIXES || segments[3] != MEDIA_PATH_SEGMENT) return null
        return segments[2]
    }

    private fun pickerStableId(contentUri: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(contentUri.toByteArray(Charsets.UTF_8))
            .joinToString("") { byte -> "%02x".format(byte) }
        return "picker:$digest"
    }

    private const val CONTENT_SCHEME = "content"
    private const val MEDIA_AUTHORITY = "media"
    private const val LOCAL_PROVIDER_AUTHORITY = "com.android.providers.media.photopicker"
    private const val MEDIA_PATH_SEGMENT = "media"
    private const val PICKER_URI_SEGMENT_COUNT = 5
    private const val PICKER_TRANSFORM_DIRECTORY = ".transforms"
    private const val SYNTHETIC_DIRECTORY = "synthetic"
    private const val PICKER_DATA_PATH_SEGMENT_COUNT = 7
    private val PICKER_PATH_PREFIXES = setOf("picker", "picker_get_content")
}
