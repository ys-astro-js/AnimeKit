package com.stratocanvas.animekit.feature.duplicates

import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun DuplicateImagesScreen(onNavigateBack: () -> Unit) {
    AnimeKitScreen(
        title = "중복됨",
        testTag = "duplicates",
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
    )
}
