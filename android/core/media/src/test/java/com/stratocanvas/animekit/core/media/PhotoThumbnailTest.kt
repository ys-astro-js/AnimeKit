package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.PhotoAvailability
import java.io.FileNotFoundException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PhotoThumbnailTest {
    @Test
    fun cachedThumbnailSuccessDoesNotRecoverMissingOrRevokedOriginal() {
        assertNull(thumbnailFailureAvailability(null))
    }

    @Test
    fun originalAccessFailuresStillReportAvailabilityChanges() {
        assertEquals(
            PhotoAvailability.Missing,
            thumbnailFailureAvailability(IllegalStateException(FileNotFoundException())),
        )
        assertEquals(
            PhotoAvailability.PermissionRevoked,
            thumbnailFailureAvailability(IllegalStateException(SecurityException())),
        )
    }
}
