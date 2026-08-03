package com.stratocanvas.animekit.feature.albums

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen

@Composable
fun CharacterDetailScreen(onNavigateBack: () -> Unit) {
    AnimeKitScreen(
        title = "",
        testTag = "character-detail",
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = {
            IconButton(
                onClick = {},
                enabled = false,
            ) {
                Icon(
                    imageVector = Icons.Filled.MoreVert,
                    contentDescription = "메뉴",
                )
            }
            TextButton(
                onClick = {},
                enabled = false,
            ) {
                Text("선택")
            }
        },
    )
}
