package com.stratocanvas.animekit.core.media

import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import coil3.compose.AsyncImage
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import java.io.FileNotFoundException
import kotlinx.coroutines.launch

@Composable
fun PhotoThumbnail(
    photo: PhotoAsset,
    onAvailabilityChanged: suspend (PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
) {
    val scope = rememberCoroutineScope()
    AsyncImage(
        model = photo.contentUri,
        contentDescription = null,
        modifier = modifier,
        contentScale = contentScale,
        onError = { state ->
            val availability = thumbnailFailureAvailability(state.result.throwable)
            if (availability != null && availability != photo.availability) {
                scope.launch { onAvailabilityChanged(availability) }
            }
        },
    )
}

internal fun thumbnailFailureAvailability(error: Throwable?): PhotoAvailability? = when {
    error == null -> null
    error.hasCause<SecurityException>() -> PhotoAvailability.PermissionRevoked
    error.hasCause<FileNotFoundException>() -> PhotoAvailability.Missing
    else -> null
}

private inline fun <reified T : Throwable> Throwable.hasCause(): Boolean {
    var current: Throwable? = this
    while (current != null) {
        if (current is T) return true
        current = current.cause
    }
    return false
}
