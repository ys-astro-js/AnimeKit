package com.stratocanvas.animekit.feature.review

import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.stratocanvas.animekit.core.designsystem.AnimeKitBottomSheetContent
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun UnresolvedScreen(
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.unresolved_title),
        testTag = "unresolved",
        modifier = modifier,
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = { DisabledSelectionAction() },
    )
}

@Composable
fun UnresolvedClusterScreen(
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitScreen(
        title = stringResource(R.string.unresolved_title),
        testTag = "unresolved-cluster",
        modifier = modifier,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = { DisabledSelectionAction() },
    )
}

@Composable
fun CharacterAssignmentScreen(
    onAddCharacter: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.character_assignment_title),
        testTag = "character-assignment",
        modifier = modifier,
    ) {
        FilledTonalButton(onClick = onAddCharacter) {
            Text(stringResource(R.string.add_character))
        }
    }
}

@Composable
fun NewCharacterScreen(modifier: Modifier = Modifier) {
    AnimeKitBottomSheetContent(
        title = stringResource(R.string.new_character_title),
        testTag = "new-character",
        modifier = modifier,
    )
}

@Composable
private fun DisabledSelectionAction() {
    TextButton(
        onClick = {},
        enabled = false,
    ) {
        Text(stringResource(R.string.select_photos))
    }
}
