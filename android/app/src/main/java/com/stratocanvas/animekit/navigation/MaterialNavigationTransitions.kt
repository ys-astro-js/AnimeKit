package com.stratocanvas.animekit.navigation

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.PathEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.LayoutDirection.Ltr
import androidx.compose.ui.unit.dp
import androidx.navigation3.scene.Scene

internal data class MaterialNavigationTransitions<T : Any>(
    val forward: AnimatedContentTransitionScope<Scene<T>>.() -> ContentTransform,
    val backward: AnimatedContentTransitionScope<Scene<T>>.() -> ContentTransform,
)

@Composable
internal fun <T : Any> rememberMaterialNavigationTransitions(): MaterialNavigationTransitions<T> {
    val distance = with(LocalDensity.current) { SharedAxisSlideDistance.roundToPx() }
    val layoutDirection = LocalLayoutDirection.current

    return remember(distance, layoutDirection) {
        MaterialNavigationTransitions(
            forward = sharedAxisXTransform(
                distance = distance,
                layoutDirection = layoutDirection,
                forward = true,
            ),
            backward = sharedAxisXTransform(
                distance = distance,
                layoutDirection = layoutDirection,
                forward = false,
            ),
        )
    }
}

private fun <T : Any> sharedAxisXTransform(
    distance: Int,
    layoutDirection: LayoutDirection,
    forward: Boolean,
): AnimatedContentTransitionScope<Scene<T>>.() -> ContentTransform {
    val forwardSign = if (layoutDirection == Ltr) 1 else -1
    val direction = if (forward) forwardSign else -forwardSign
    val spatialSpec = tween<IntOffset>(
        durationMillis = SharedAxisDurationMillis,
        easing = EmphasizedEasing,
    )

    return {
        val enter = slideInHorizontally(
            animationSpec = spatialSpec,
            initialOffsetX = { direction * distance },
        ) + fadeIn(
            animationSpec = tween(
                durationMillis = SharedAxisDurationMillis,
                easing = FadeThroughInEasing,
            ),
        )
        val exit = slideOutHorizontally(
            animationSpec = spatialSpec,
            targetOffsetX = { -direction * distance },
        ) + fadeOut(
            animationSpec = tween(
                durationMillis = SharedAxisDurationMillis,
                easing = FadeThroughOutEasing,
            ),
        )
        enter togetherWith exit
    }
}

// Material Shared Axis X uses the M3 long-1 duration, emphasized easing, a 30 dp
// translation, and a 35% fade-through point. Navigation3 does not currently expose
// this Material transition as a Compose component.
private val SharedAxisSlideDistance = 30.dp
private const val SharedAxisDurationMillis = 450
private const val FadeThroughThreshold = 0.35f
private val EmphasizedEasing = PathEasing(
    Path().apply {
        moveTo(0f, 0f)
        cubicTo(0.05f, 0f, 0.133333f, 0.06f, 0.166666f, 0.4f)
        cubicTo(0.208333f, 0.82f, 0.25f, 1f, 1f, 1f)
    },
)
private val FadeThroughOutEasing = Easing { fraction ->
    (EmphasizedEasing.transform(fraction) / FadeThroughThreshold).coerceIn(0f, 1f)
}
private val FadeThroughInEasing = Easing { fraction ->
    ((EmphasizedEasing.transform(fraction) - FadeThroughThreshold) /
        (1f - FadeThroughThreshold)).coerceIn(0f, 1f)
}
