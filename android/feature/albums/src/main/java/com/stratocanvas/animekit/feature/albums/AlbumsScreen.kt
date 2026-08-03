package com.stratocanvas.animekit.feature.albums

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun AlbumsScreen(
    onOpenSettings: () -> Unit,
    onAddPhotos: () -> Unit,
    isAddPhotosEnabled: Boolean = false,
) {
    AnimeKitScreen(
        title = "캐릭터",
        testTag = "albums",
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.None,
        navigationContent = {
            IconButton(onClick = onOpenSettings) {
                Icon(
                    imageVector = Icons.Filled.Settings,
                    contentDescription = "설정",
                )
            }
        },
        actions = {
            FilledIconButton(
                onClick = onAddPhotos,
                enabled = isAddPhotosEnabled,
            ) {
                Icon(
                    imageVector = Icons.Filled.Add,
                    contentDescription = "사진 추가",
                )
            }
        },
    )
}
