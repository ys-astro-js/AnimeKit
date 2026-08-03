package com.stratocanvas.animekit.feature.settings

import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun SettingsScreen(onClose: () -> Unit) {
    AnimeKitScreen(
        title = "설정",
        testTag = "settings",
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Close,
        onNavigateBack = onClose,
    )
}
