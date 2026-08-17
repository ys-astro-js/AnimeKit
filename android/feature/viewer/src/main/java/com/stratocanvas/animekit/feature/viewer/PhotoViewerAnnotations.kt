package com.stratocanvas.animekit.feature.viewer

import android.graphics.Paint
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import com.stratocanvas.animekit.core.domain.PhotoViewerAnnotationHead
import kotlin.math.roundToInt
import me.saket.telephoto.ExperimentalTelephotoApi
import me.saket.telephoto.zoomable.Viewport
import me.saket.telephoto.zoomable.ZoomableState
import me.saket.telephoto.zoomable.spatial.CoordinateSpace

@OptIn(ExperimentalTelephotoApi::class)
@Composable
internal fun PhotoViewerHeadAnnotations(
    heads: List<PhotoViewerAnnotationHead>,
    showCharacterNames: Boolean,
    zoomableState: ZoomableState,
    modifier: Modifier = Modifier,
) {
    val transformation = zoomableState.contentTransformation
    if (!transformation.isSpecified || heads.isEmpty()) {
        return
    }
    val displayedImage = with(zoomableState.coordinateSystem) {
        contentBounds(clipToViewport = false).rectIn(CoordinateSpace.Viewport)
    }
    if (displayedImage.isEmpty) {
        return
    }
    val contentRect = ViewportRect(
        left = displayedImage.left,
        top = displayedImage.top,
        right = displayedImage.right,
        bottom = displayedImage.bottom,
    )
    val userZoom = transformation.scaleMetadata.userZoom
    val highlightColor = MaterialTheme.colorScheme.primary
    val otherColor = MaterialTheme.colorScheme.onSurface
    val highlightLabelText = MaterialTheme.colorScheme.onPrimary
    val otherLabelText = MaterialTheme.colorScheme.surface
    val textMeasurer = rememberTextMeasurer()
    val baseLabelStyle = MaterialTheme.typography.bodySmall
    val labelTextStyle = baseLabelStyle.copy(
        fontWeight = FontWeight.Bold,
        fontSize = baseLabelStyle.fontSize * userZoom,
    )
    val density = LocalDensity.current
    val contentMarginPx = with(density) { HeadAnnotationStyle.labelContentMargin.toPx() }
    val labelMaxWidthPx = (contentRect.width - contentMarginPx * 2f).toInt().coerceAtLeast(0)

    Box(modifier.fillMaxSize()) {
        Canvas(Modifier.fillMaxSize()) {
            heads.forEach { head ->
                val box = head.bounds.mapOnto(contentRect)
                if (box.isEmpty) {
                    return@forEach
                }
                drawAnnotationCorners(
                    box = box,
                    color = if (head.isHighlighted) highlightColor else otherColor,
                    userZoom = userZoom,
                )
            }
        }
        if (showCharacterNames) {
            val horizontalPadding = HeadAnnotationStyle.labelHorizontalPadding * userZoom
            val verticalPadding = HeadAnnotationStyle.labelVerticalPadding * userZoom
            val cornerRadius = HeadAnnotationStyle.cornerRadius * userZoom
            val labelCenterOffset = with(density) {
                HeadAnnotationStyle.labelCenterOffset.toPx() * userZoom
            }
            val scaledContentMargin = contentMarginPx * userZoom
            heads.forEach { head ->
                val name = head.characterName ?: return@forEach
                val box = head.bounds.mapOnto(contentRect)
                if (box.isEmpty) {
                    return@forEach
                }
                val measured = textMeasurer.measure(
                    text = name,
                    style = labelTextStyle,
                    overflow = TextOverflow.Ellipsis,
                    maxLines = 1,
                    constraints = Constraints(maxWidth = labelMaxWidthPx),
                )
                val labelWidth = with(density) {
                    measured.size.width + horizontalPadding.toPx() * 2f
                }
                val labelHeight = with(density) {
                    measured.size.height + verticalPadding.toPx() * 2f
                }
                val frame = annotationLabelFrame(
                    box = box,
                    labelWidth = labelWidth,
                    labelHeight = labelHeight,
                    contentRect = contentRect,
                    labelCenterOffset = labelCenterOffset,
                    contentMargin = scaledContentMargin,
                )
                if (frame.isEmpty) {
                    return@forEach
                }
                val outlineColor = if (head.isHighlighted) highlightColor else otherColor
                Text(
                    text = name,
                    modifier = Modifier
                        .offset { IntOffset(frame.left.roundToInt(), frame.top.roundToInt()) }
                        .widthIn(max = with(density) { frame.width.toDp() })
                        .background(outlineColor, RoundedCornerShape(cornerRadius))
                        .padding(horizontal = horizontalPadding, vertical = verticalPadding),
                    color = if (head.isHighlighted) highlightLabelText else otherLabelText,
                    style = labelTextStyle,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

private fun DrawScope.drawAnnotationCorners(
    box: ViewportRect,
    color: Color,
    userZoom: Float,
) {
    val rect = Rect(box.left, box.top, box.right, box.bottom)
    val path = annotationCornerPath(
        rect = rect,
        cornerRadiusPx = HeadAnnotationStyle.cornerRadius.toPx() * userZoom,
        maxCornerLengthPx = HeadAnnotationStyle.maxCornerLength.toPx() * userZoom,
    )
    val strokeWidth = HeadAnnotationStyle.strokeWidth.toPx() * userZoom
    val shadowRadius = HeadAnnotationStyle.shadowRadius.toPx() * userZoom
    val shadowOffsetY = HeadAnnotationStyle.shadowOffsetY.toPx() * userZoom
    val shadowColor = Color.Black.copy(alpha = HeadAnnotationStyle.shadowOpacity).toArgb()
    drawIntoCanvas { canvas ->
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            this.strokeWidth = strokeWidth
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            this.color = color.toArgb()
            setShadowLayer(shadowRadius, 0f, shadowOffsetY, shadowColor)
        }
        canvas.nativeCanvas.drawPath(path.asAndroidPath(), paint)
    }
}
