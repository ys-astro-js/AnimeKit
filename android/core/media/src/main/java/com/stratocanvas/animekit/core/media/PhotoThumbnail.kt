package com.stratocanvas.animekit.core.media

import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import coil3.compose.AsyncImage
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import java.io.FileNotFoundException
import kotlinx.coroutines.launch

@Composable
fun PhotoThumbnail(
    photo: PhotoAsset,
    repository: AnimeKitRepository,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
) {
    PhotoThumbnail(
        photo = photo,
        onAvailabilityChanged = { availability ->
            repository.updateAvailability(mapOf(photo.id to availability))
        },
        modifier = modifier,
        contentScale = contentScale,
    )
}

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
        onSuccess = {
            if (photo.availability != PhotoAvailability.Available &&
                photo.availability != PhotoAvailability.PersistGrantFailed
            ) {
                scope.launch { onAvailabilityChanged(PhotoAvailability.Available) }
            }
        },
        onError = { state ->
            val availability = when {
                state.result.throwable.hasCause<SecurityException>() ->
                    PhotoAvailability.PermissionRevoked

                state.result.throwable.hasCause<FileNotFoundException>() ->
                    PhotoAvailability.Missing

                else -> null
            }
            if (availability != null && availability != photo.availability) {
                scope.launch { onAvailabilityChanged(availability) }
            }
        },
    )
}

private inline fun <reified T : Throwable> Throwable.hasCause(): Boolean {
    var current: Throwable? = this
    while (current != null) {
        if (current is T) return true
        current = current.cause
    }
    return false
}
