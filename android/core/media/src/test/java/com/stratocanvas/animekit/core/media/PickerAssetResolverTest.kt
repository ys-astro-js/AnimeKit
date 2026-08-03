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
    fun localPickerDataPathResolvesMediaStoreIdentity() {
        val dataPath = "/storage/emulated/0/DCIM/local.jpg"

        val photo = PickerAssetResolver.resolve(
            contentUri = localPickerUri("101"),
            metadata = PickerMetadata(dataPath = dataPath, displayName = "local.jpg"),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = { path ->
                if (path == dataPath) MediaStoreIdentity("external_primary", 42) else null
            },
        )

        assertEquals("media:external_primary:42", photo.id)
        assertEquals("external_primary", photo.mediaStoreVolume)
        assertEquals(42L, photo.mediaStoreId)
        assertEquals(localPickerUri("101"), photo.contentUri)
    }

    @Test
    fun cloudPickerItemsNeverUseLocalPathIdentityAndRemainDistinct() {
        val metadata = PickerMetadata(dataPath = "/storage/emulated/0/DCIM/local.jpg")
        val lookup: (String) -> MediaStoreIdentity? = {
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
