package com.stratocanvas.animekit.feature.albums

import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.R as DesignSystemR

@Composable
fun CharacterDetailScreen(
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = "",
        testTag = "character-detail",
        modifier = modifier,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = {
            IconButton(
                onClick = {},
                enabled = false,
            ) {
                Icon(
                    painter = painterResource(DesignSystemR.drawable.material_symbol_more_vert_24),
                    contentDescription = stringResource(R.string.open_character_menu),
                )
            }
            TextButton(
                onClick = {},
                enabled = false,
            ) {
                Text(stringResource(R.string.select_photos))
            }
        },
    )
}
