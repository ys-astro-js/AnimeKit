package com.stratocanvas.animekit.core.designsystem

import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.SharedTransitionScope.ResizeMode.Companion.scaleToBounds
import androidx.compose.animation.core.animateDp
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

@Immutable
private data class AnimeKitSharedTransitionContext(
    val sharedTransitionScope: SharedTransitionScope,
    val animatedVisibilityScope: AnimatedVisibilityScope,
)

private val LocalAnimeKitSharedTransitionContext =
    staticCompositionLocalOf<AnimeKitSharedTransitionContext?> { null }

enum class AnimeKitContainerTransformState {
    Collapsed,
    Expanded,
}

enum class AnimeKitContainerTransformScale {
    FullScreen,
    PartialScreen,
}

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun AnimeKitSharedTransitionProvider(
    sharedTransitionScope: SharedTransitionScope,
    animatedVisibilityScope: AnimatedVisibilityScope,
    content: @Composable () -> Unit,
) {
    if (LocalAnimeKitSharedTransitionContext.current != null) {
        content()
        return
    }
    CompositionLocalProvider(
        LocalAnimeKitSharedTransitionContext provides AnimeKitSharedTransitionContext(
            sharedTransitionScope = sharedTransitionScope,
            animatedVisibilityScope = animatedVisibilityScope,
        ),
        content = content,
    )
}

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun Modifier.animeKitContainerTransform(
    key: String,
    state: AnimeKitContainerTransformState,
    scale: AnimeKitContainerTransformScale = AnimeKitContainerTransformScale.FullScreen,
): Modifier {
    val context = LocalAnimeKitSharedTransitionContext.current ?: return this
    val motionScheme = MaterialTheme.motionScheme
    val spatialSpec = when (scale) {
        AnimeKitContainerTransformScale.FullScreen -> motionScheme.slowSpatialSpec<Rect>()
        AnimeKitContainerTransformScale.PartialScreen -> motionScheme.defaultSpatialSpec<Rect>()
    }
    val effectsSpec = when (scale) {
        AnimeKitContainerTransformScale.FullScreen -> motionScheme.slowEffectsSpec<Float>()
        AnimeKitContainerTransformScale.PartialScreen -> motionScheme.defaultEffectsSpec<Float>()
    }
    val cornerSpec = when (scale) {
        AnimeKitContainerTransformScale.FullScreen -> motionScheme.slowSpatialSpec<Dp>()
        AnimeKitContainerTransformScale.PartialScreen -> motionScheme.defaultSpatialSpec<Dp>()
    }
    val boundsTransform = remember(spatialSpec) {
        BoundsTransform { _, _ -> spatialSpec }
    }
    val cornerRadius by context.animatedVisibilityScope.transition.animateDp(
        transitionSpec = { cornerSpec },
        label = "container corner radius $key",
    ) { visibility ->
        state.cornerRadius(visibility)
    }
    val shape = RoundedCornerShape(
        cornerRadius.coerceIn(
            minimumValue = 0.dp,
            maximumValue = AnimeKitMediaGridDefaults.AlbumItemCornerRadius,
        ),
    )
    return with(context.sharedTransitionScope) {
        sharedBounds(
            sharedContentState = rememberSharedContentState(key),
            animatedVisibilityScope = context.animatedVisibilityScope,
            enter = fadeIn(animationSpec = effectsSpec),
            exit = fadeOut(animationSpec = effectsSpec),
            boundsTransform = boundsTransform,
            resizeMode = scaleToBounds(
                contentScale = ContentScale.FillWidth,
                alignment = Alignment.TopStart,
            ),
            clipInOverlayDuringTransition = OverlayClip(shape),
        ).clip(shape)
    }
}

private fun AnimeKitContainerTransformState.cornerRadius(visibility: EnterExitState): Dp = when (this) {
    AnimeKitContainerTransformState.Collapsed -> when (visibility) {
        EnterExitState.PreEnter, EnterExitState.PostExit -> 0.dp
        EnterExitState.Visible -> AnimeKitMediaGridDefaults.AlbumItemCornerRadius
    }
    AnimeKitContainerTransformState.Expanded -> when (visibility) {
        EnterExitState.PreEnter, EnterExitState.PostExit -> {
            AnimeKitMediaGridDefaults.AlbumItemCornerRadius
        }
        EnterExitState.Visible -> 0.dp
    }
}
