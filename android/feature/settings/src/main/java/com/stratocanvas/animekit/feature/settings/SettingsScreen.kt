package com.stratocanvas.animekit.feature.settings

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent

@Composable
fun SettingsScreen(modifier: Modifier = Modifier) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.settings_title),
        testTag = "settings",
        modifier = modifier,
    )
}
