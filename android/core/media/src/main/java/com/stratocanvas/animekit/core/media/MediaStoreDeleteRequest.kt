package com.stratocanvas.animekit.core.media

import android.content.ContentResolver
import android.content.ContentUris
import android.content.IntentSender
import android.os.Build
import android.provider.MediaStore
import com.stratocanvas.animekit.core.domain.PhotoAsset

class MediaStoreDeleteUnavailableException :
    IllegalStateException("MediaStore delete approval is unavailable for these photos")

fun createMediaStoreDeleteRequest(
    resolver: ContentResolver,
    photos: List<PhotoAsset>,
): IntentSender {
    validateMediaStoreDeleteRequestSize(photos.size)
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
        throw MediaStoreDeleteUnavailableException()
    }
    val uris = photos.map { photo ->
        val volume = photo.mediaStoreVolume ?: throw MediaStoreDeleteUnavailableException()
        val mediaStoreId = photo.mediaStoreId ?: throw MediaStoreDeleteUnavailableException()
        ContentUris.withAppendedId(MediaStore.Images.Media.getContentUri(volume), mediaStoreId)
    }
    return MediaStore.createDeleteRequest(resolver, uris).intentSender
}

const val MEDIA_STORE_DELETE_REQUEST_MAX_URIS = 2_000

internal fun validateMediaStoreDeleteRequestSize(photoCount: Int) {
    if (photoCount !in 1..MEDIA_STORE_DELETE_REQUEST_MAX_URIS) {
        throw MediaStoreDeleteUnavailableException()
    }
}
