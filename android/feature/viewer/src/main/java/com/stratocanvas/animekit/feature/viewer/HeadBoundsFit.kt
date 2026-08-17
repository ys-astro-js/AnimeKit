package com.stratocanvas.animekit.feature.viewer

import com.stratocanvas.animekit.core.domain.HeadBounds
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

data class ViewportRect(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top
    val midX: Float get() = left + width / 2f
    val midY: Float get() = top + height / 2f
    val isEmpty: Boolean get() = width <= 0f || height <= 0f
}

fun contentScaleFitRect(
    viewportWidth: Float,
    viewportHeight: Float,
    imageWidth: Float,
    imageHeight: Float,
): ViewportRect {
    require(viewportWidth > 0f && viewportHeight > 0f)
    require(imageWidth > 0f && imageHeight > 0f)
    val scale = minOf(viewportWidth / imageWidth, viewportHeight / imageHeight)
    val scaledWidth = imageWidth * scale
    val scaledHeight = imageHeight * scale
    val left = (viewportWidth - scaledWidth) / 2f
    val top = (viewportHeight - scaledHeight) / 2f
    return ViewportRect(left, top, left + scaledWidth, top + scaledHeight)
}

fun HeadBounds.toContentFitRect(contentRect: ViewportRect): ViewportRect = ViewportRect(
    left = contentRect.left + left * contentRect.width,
    top = contentRect.top + top * contentRect.height,
    right = contentRect.left + right * contentRect.width,
    bottom = contentRect.top + bottom * contentRect.height,
)

fun HeadBounds.mapOnto(contentRect: ViewportRect): ViewportRect =
    toContentFitRect(contentRect).intersect(contentRect)

fun HeadBounds.toImageRect(imageWidth: Float, imageHeight: Float): ViewportRect {
    require(imageWidth > 0f && imageHeight > 0f)
    return mapOnto(ViewportRect(0f, 0f, imageWidth, imageHeight))
}

fun ViewportRect.intersect(other: ViewportRect): ViewportRect {
    val left = max(left, other.left)
    val top = max(top, other.top)
    val right = min(right, other.right)
    val bottom = min(bottom, other.bottom)
    if (right <= left || bottom <= top) {
        return ViewportRect(left, top, left, top)
    }
    return ViewportRect(left, top, right, bottom)
}

fun annotationLabelFrame(
    box: ViewportRect,
    labelWidth: Float,
    labelHeight: Float,
    contentRect: ViewportRect,
    labelCenterOffset: Float,
    contentMargin: Float,
): ViewportRect {
    val available = ViewportRect(
        left = contentRect.left + contentMargin,
        top = contentRect.top + contentMargin,
        right = contentRect.right - contentMargin,
        bottom = contentRect.bottom - contentMargin,
    )
    if (available.isEmpty) {
        return ViewportRect(0f, 0f, 0f, 0f)
    }
    val width = min(ceil(labelWidth), available.width)
    val height = min(ceil(labelHeight), available.height)
    val minCenterX = available.left + width / 2f
    val maxCenterX = available.right - width / 2f
    val x = min(max(box.midX, minCenterX), max(minCenterX, maxCenterX))
    val minCenterY = available.top + height / 2f
    val maxCenterY = available.bottom - height / 2f
    val y = min(box.bottom + labelCenterOffset, max(minCenterY, maxCenterY))
    return ViewportRect(
        left = x - width / 2f,
        top = y - height / 2f,
        right = x + width / 2f,
        bottom = y + height / 2f,
    )
}
