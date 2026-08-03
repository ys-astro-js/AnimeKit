package com.stratocanvas.animekit.feature.albums

import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR

@Composable
fun AlbumsScreen(
    onOpenSettings: () -> Unit,
    onAddPhotos: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.albums_title),
        testTag = "albums",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        actions = {
            IconButton(onClick = onOpenSettings) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_settings_24),
                    contentDescription = stringResource(R.string.open_settings),
                )
            }
        },
        floatingActionButton = {
            if (onAddPhotos != null) {
                FloatingActionButton(onClick = onAddPhotos) {
                    Icon(
                        painter = painterResource(DesignSystemR.drawable.material_symbol_add_24),
                        contentDescription = stringResource(R.string.add_photos),
                    )
                }
            }
        },
    )
}
