package com.stratocanvas.animekit.core.media

import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil3.request.ImageRequest
import coil3.request.transformations
import coil3.compose.AsyncImage
import coil3.size.Size
import coil3.transform.Transformation
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import java.io.FileNotFoundException
import kotlin.math.ceil
import kotlin.math.floor
import kotlinx.coroutines.launch

@Composable
fun PhotoThumbnail(
    photo: PhotoAsset,
    onAvailabilityChanged: suspend (PhotoAvailability) -> Unit,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
    alignment: Alignment = Alignment.Center,
    cropBounds: HeadBounds? = null,
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val model = remember(photo.contentUri, cropBounds) {
        ImageRequest.Builder(context)
            .data(photo.contentUri)
            .apply {
                if (cropBounds != null) transformations(HeadCropTransformation(cropBounds))
            }
            .build()
    }
    AsyncImage(
        model = model,
        contentDescription = null,
        modifier = modifier,
        contentScale = contentScale,
        alignment = alignment,
        onError = { state ->
            val availability = thumbnailFailureAvailability(state.result.throwable)
            if (availability != null && availability != photo.availability) {
                scope.launch { onAvailabilityChanged(availability) }
            }
        },
    )
}

internal data class HeadCropRect(
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
)

internal fun headCropRect(
    bounds: HeadBounds,
    sourceWidth: Int,
    sourceHeight: Int,
): HeadCropRect? {
    if (sourceWidth <= 0 || sourceHeight <= 0) return null
    val left = floor(bounds.left.coerceIn(0f, 1f) * sourceWidth).toInt()
    val top = floor(bounds.top.coerceIn(0f, 1f) * sourceHeight).toInt()
    val right = ceil(bounds.right.coerceIn(0f, 1f) * sourceWidth).toInt()
    val bottom = ceil(bounds.bottom.coerceIn(0f, 1f) * sourceHeight).toInt()
    if (right <= left || bottom <= top) return null
    return HeadCropRect(
        left = left,
        top = top,
        width = right - left,
        height = bottom - top,
    )
}

private class HeadCropTransformation(
    private val bounds: HeadBounds,
) : Transformation() {
    override val cacheKey: String = "head-crop:${bounds.left},${bounds.top},${bounds.right},${bounds.bottom}"

    override suspend fun transform(input: coil3.Bitmap, size: Size): coil3.Bitmap {
        val rect = requireNotNull(headCropRect(bounds, input.width, input.height)) {
            "Head bounds do not intersect the source image: $bounds"
        }
        return Bitmap.createBitmap(input, rect.left, rect.top, rect.width, rect.height)
    }
}

internal fun thumbnailFailureAvailability(error: Throwable): PhotoAvailability? = when {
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
