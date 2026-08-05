package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoAccessRequestState

internal object PhotoPermissionPolicy {
    const val READ_EXTERNAL_STORAGE = "android.permission.READ_EXTERNAL_STORAGE"
    const val READ_MEDIA_IMAGES = "android.permission.READ_MEDIA_IMAGES"
    const val READ_MEDIA_VISUAL_USER_SELECTED =
        "android.permission.READ_MEDIA_VISUAL_USER_SELECTED"

    fun access(
        sdkInt: Int,
        hasPermission: (String) -> Boolean,
    ): PhotoLibraryAccess = when {
        sdkInt >= 34 && hasPermission(READ_MEDIA_IMAGES) -> PhotoLibraryAccess.Full
        sdkInt >= 34 && hasPermission(READ_MEDIA_VISUAL_USER_SELECTED) ->
            PhotoLibraryAccess.Partial

        sdkInt >= 33 && hasPermission(READ_MEDIA_IMAGES) -> PhotoLibraryAccess.Full
        sdkInt < 33 && hasPermission(READ_EXTERNAL_STORAGE) -> PhotoLibraryAccess.Full
        else -> PhotoLibraryAccess.Denied
    }

    fun fullAccessRequestPermissions(sdkInt: Int): List<String> = when {
        sdkInt >= 34 -> listOf(READ_MEDIA_IMAGES, READ_MEDIA_VISUAL_USER_SELECTED)
        sdkInt >= 33 -> listOf(READ_MEDIA_IMAGES)
        else -> listOf(READ_EXTERNAL_STORAGE)
    }

    fun requestState(
        wasRequested: Boolean,
        shouldShowRationale: Boolean,
    ): PhotoAccessRequestState = when {
        !wasRequested -> PhotoAccessRequestState.NotRequested
        shouldShowRationale -> PhotoAccessRequestState.DeniedCanAskAgain
        else -> PhotoAccessRequestState.DeniedPermanently
    }
}

fun photoAccessRequestState(
    wasRequested: Boolean,
    shouldShowRationale: Boolean,
): PhotoAccessRequestState = PhotoPermissionPolicy.requestState(
    wasRequested = wasRequested,
    shouldShowRationale = shouldShowRationale,
)
