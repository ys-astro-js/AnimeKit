package com.stratocanvas.animekit.feature.viewer

import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen

@Composable
fun PhotoViewerScreen(onClose: () -> Unit) {
    AnimeKitScreen(
        title = "",
        testTag = "photo-viewer",
        navigationAction = AnimeKitNavigationAction.Close,
        onNavigateBack = onClose,
    )
}
