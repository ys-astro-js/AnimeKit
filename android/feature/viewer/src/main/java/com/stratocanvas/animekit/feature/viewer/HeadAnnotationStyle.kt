package com.stratocanvas.animekit.feature.viewer

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.unit.dp

object HeadAnnotationStyle {
    val cornerRadius = 4.dp
    val strokeWidth = 3.dp
    val maxCornerLength = 20.dp
    const val shadowOpacity = 0.28f
    val shadowRadius = 2.dp
    val shadowOffsetY = 1.dp
    val labelHorizontalPadding = 8.dp
    val labelVerticalPadding = 4.dp
    val labelCenterOffset = 15.dp
    val labelContentMargin = 8.dp
}

fun annotationCornerLength(
    width: Float,
    height: Float,
    maxCornerLength: Float,
): Float = minOf(maxCornerLength, minOf(width, height) / 2f)

fun annotationCornerRadius(
    cornerLength: Float,
    maxRadius: Float,
): Float = minOf(maxRadius, cornerLength / 2f)

fun annotationCornerPath(
    rect: Rect,
    cornerRadiusPx: Float,
    maxCornerLengthPx: Float,
): Path {
    val path = Path()
    val cornerLength = annotationCornerLength(rect.width, rect.height, maxCornerLengthPx)
    val radius = annotationCornerRadius(cornerLength, cornerRadiusPx)
    if (cornerLength <= 0f) {
        return path
    }

    path.moveTo(rect.left, rect.top + cornerLength)
    path.lineTo(rect.left, rect.top + radius)
    path.quadraticTo(rect.left, rect.top, rect.left + radius, rect.top)
    path.lineTo(rect.left + cornerLength, rect.top)

    path.moveTo(rect.right - cornerLength, rect.top)
    path.lineTo(rect.right - radius, rect.top)
    path.quadraticTo(rect.right, rect.top, rect.right, rect.top + radius)
    path.lineTo(rect.right, rect.top + cornerLength)

    path.moveTo(rect.right, rect.bottom - cornerLength)
    path.lineTo(rect.right, rect.bottom - radius)
    path.quadraticTo(rect.right, rect.bottom, rect.right - radius, rect.bottom)
    path.lineTo(rect.right - cornerLength, rect.bottom)

    path.moveTo(rect.left + cornerLength, rect.bottom)
    path.lineTo(rect.left + radius, rect.bottom)
    path.quadraticTo(rect.left, rect.bottom, rect.left, rect.bottom - radius)
    path.lineTo(rect.left, rect.bottom - cornerLength)

    return path
}
