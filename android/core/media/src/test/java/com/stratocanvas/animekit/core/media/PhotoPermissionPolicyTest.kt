package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.PhotoAccessRequestState
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import org.junit.Assert.assertEquals
import org.junit.Test

class PhotoPermissionPolicyTest {
    @Test
    fun requestHistoryAndRationaleDistinguishFirstTemporaryAndPermanentDenials() {
        assertEquals(
            PhotoAccessRequestState.NotRequested,
            photoAccessRequestState(
                wasRequested = false,
                shouldShowRationale = false,
            ),
        )
        assertEquals(
            PhotoAccessRequestState.DeniedCanAskAgain,
            photoAccessRequestState(
                wasRequested = true,
                shouldShowRationale = true,
            ),
        )
        assertEquals(
            PhotoAccessRequestState.DeniedPermanently,
            photoAccessRequestState(
                wasRequested = true,
                shouldShowRationale = false,
            ),
        )
    }

    @Test
    fun api30Through32UsesLegacyPermission() {
        listOf(30, 31, 32).forEach { sdk ->
            assertEquals(
                PhotoLibraryAccess.Full,
                access(sdk, PhotoPermissionPolicy.READ_EXTERNAL_STORAGE),
            )
            assertEquals(PhotoLibraryAccess.Denied, access(sdk))
            assertEquals(
                listOf(PhotoPermissionPolicy.READ_EXTERNAL_STORAGE),
                PhotoPermissionPolicy.fullAccessRequestPermissions(sdk),
            )
        }
    }

    @Test
    fun api33HasOnlyFullOrDeniedImageAccess() {
        assertEquals(
            PhotoLibraryAccess.Full,
            access(33, PhotoPermissionPolicy.READ_MEDIA_IMAGES),
        )
        assertEquals(PhotoLibraryAccess.Denied, access(33))
        assertEquals(
            listOf(PhotoPermissionPolicy.READ_MEDIA_IMAGES),
            PhotoPermissionPolicy.fullAccessRequestPermissions(33),
        )
    }

    @Test
    fun api34AndNewerDistinguishesFullPartialAndDenied() {
        listOf(34, 36).forEach { sdk ->
            assertEquals(
                PhotoLibraryAccess.Full,
                access(
                    sdk,
                    PhotoPermissionPolicy.READ_MEDIA_IMAGES,
                    PhotoPermissionPolicy.READ_MEDIA_VISUAL_USER_SELECTED,
                ),
            )
            assertEquals(
                PhotoLibraryAccess.Partial,
                access(sdk, PhotoPermissionPolicy.READ_MEDIA_VISUAL_USER_SELECTED),
            )
            assertEquals(PhotoLibraryAccess.Denied, access(sdk))
            assertEquals(
                listOf(
                    PhotoPermissionPolicy.READ_MEDIA_IMAGES,
                    PhotoPermissionPolicy.READ_MEDIA_VISUAL_USER_SELECTED,
                ),
                PhotoPermissionPolicy.fullAccessRequestPermissions(sdk),
            )
        }
    }

    private fun access(sdk: Int, vararg permissions: String): PhotoLibraryAccess {
        val granted = permissions.toSet()
        return PhotoPermissionPolicy.access(sdk, granted::contains)
    }
}
