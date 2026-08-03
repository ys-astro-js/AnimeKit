package com.stratocanvas.animekit.feature.duplicates

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun DuplicateImagesScreen(
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.duplicates_title),
        testTag = "duplicates",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
    )
}
