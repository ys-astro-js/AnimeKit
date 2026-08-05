package com.stratocanvas.animekit.core.media

import org.junit.Assert.assertThrows
import org.junit.Test

class MediaStoreDeleteRequestTest {
    @Test
    fun acceptsOnlyPlatformSupportedBatchSizes() {
        validateMediaStoreDeleteRequestSize(1)
        validateMediaStoreDeleteRequestSize(MEDIA_STORE_DELETE_REQUEST_MAX_URIS)

        assertThrows(MediaStoreDeleteUnavailableException::class.java) {
            validateMediaStoreDeleteRequestSize(0)
        }
        assertThrows(MediaStoreDeleteUnavailableException::class.java) {
            validateMediaStoreDeleteRequestSize(MEDIA_STORE_DELETE_REQUEST_MAX_URIS + 1)
        }
    }
}
