package com.stratocanvas.animekit.core.media

import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PickerAssetResolverTest {
    @Test
    fun pickerProjectionUsesOnlyPickerColumns() {
        val projection = pickerProjection(Build.VERSION_CODES.UPSIDE_DOWN_CAKE).toSet()

        assertFalse("_id" in projection)
        assertFalse("volume_name" in projection)
        assertEquals(
            setOf(
                PickerColumnNames.DATA,
                PickerColumnNames.DISPLAY_NAME,
                PickerColumnNames.MIME_TYPE,
                PickerColumnNames.SIZE,
                PickerColumnNames.DATE_TAKEN,
                PickerColumnNames.WIDTH,
                PickerColumnNames.HEIGHT,
            ),
            projection,
        )
    }

    @Test
    fun localPickerSyntheticDataPathResolvesMediaStoreIdentity() {
        val dataPath =
            "/sdcard/.transforms/synthetic/picker/0/com.android.providers.media.photopicker/media/42.jpg"

        val photo = PickerAssetResolver.resolve(
            contentUri = localPickerUri("101"),
            metadata = PickerMetadata(dataPath = dataPath, displayName = "local.jpg"),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = { mediaStoreId ->
                if (mediaStoreId == 42L) {
                    MediaStoreIdentity("external_primary", mediaStoreId)
                } else {
                    null
                }
            },
        )

        assertEquals("media:external_primary:42", photo.id)
        assertEquals("external_primary", photo.mediaStoreVolume)
        assertEquals(42L, photo.mediaStoreId)
        assertEquals(localPickerUri("101"), photo.contentUri)
    }

    @Test
    fun localPickerNonSyntheticPathDoesNotGuessMediaStoreIdentity() {
        var lookupCalled = false

        val photo = PickerAssetResolver.resolve(
            contentUri = localPickerUri("101"),
            metadata = PickerMetadata(dataPath = "/storage/emulated/0/DCIM/42.jpg"),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = {
                lookupCalled = true
                MediaStoreIdentity("external_primary", 42)
            },
        )

        assertFalse(lookupCalled)
        assertNull(photo.mediaStoreId)
    }

    @Test
    fun cloudPickerItemsNeverUseLocalPathIdentityAndRemainDistinct() {
        val metadata = PickerMetadata(
            dataPath = "/sdcard/.transforms/synthetic/picker/0/cloud.provider/media/42.jpg",
        )
        val lookup: (Long) -> MediaStoreIdentity? = {
            MediaStoreIdentity("external_primary", 42)
        }

        val first = PickerAssetResolver.resolve(
            contentUri = cloudPickerUri("cloud.provider", "101"),
            metadata = metadata,
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = lookup,
        )
        val second = PickerAssetResolver.resolve(
            contentUri = cloudPickerUri("cloud.provider", "102"),
            metadata = metadata,
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = lookup,
        )

        assertNull(first.mediaStoreId)
        assertNull(second.mediaStoreId)
        assertNotEquals(first.id, second.id)
    }

    private fun localPickerUri(id: String) =
        "content://media/picker/0/com.android.providers.media.photopicker/media/$id"

    private fun cloudPickerUri(authority: String, id: String) =
        "content://media/picker/0/$authority/media/$id"
}
