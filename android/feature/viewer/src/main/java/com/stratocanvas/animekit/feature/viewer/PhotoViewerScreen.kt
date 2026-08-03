package com.stratocanvas.animekit.feature.viewer

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent

@Composable
fun PhotoViewerScreen(modifier: Modifier = Modifier) {
    AnimeKitBottomSheetContent(
        title = "",
        testTag = "photo-viewer",
        modifier = modifier,
    )
}
