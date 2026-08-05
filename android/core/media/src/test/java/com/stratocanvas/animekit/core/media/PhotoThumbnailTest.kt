package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import java.io.FileNotFoundException
import org.junit.Assert.assertEquals
import org.junit.Test

class PhotoThumbnailTest {
    @Test
    fun headCropUsesOutwardPixelBoundsAndClampsToTheImage() {
        assertEquals(
            HeadCropRect(left = 10, top = 40, width = 71, height = 120),
            headCropRect(
                bounds = HeadBounds(left = 0.05f, top = 0.1f, right = 0.405f, bottom = 0.4f),
                sourceWidth = 200,
                sourceHeight = 400,
            ),
        )
        assertEquals(
            HeadCropRect(left = 0, top = 0, width = 200, height = 400),
            headCropRect(
                bounds = HeadBounds(left = -0.5f, top = -0.5f, right = 1.5f, bottom = 1.5f),
                sourceWidth = 200,
                sourceHeight = 400,
            ),
        )
    }

    @Test
    fun emptyHeadCropIsRejected() {
        assertEquals(
            null,
            headCropRect(
                bounds = HeadBounds(left = 0.8f, top = 0.2f, right = 0.4f, bottom = 0.7f),
                sourceWidth = 200,
                sourceHeight = 400,
            ),
        )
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
