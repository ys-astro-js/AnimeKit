package com.stratocanvas.animekit.feature.review

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import com.stratocanvas.animekit.core.designsystem.AnimeKitNavigationAction
import com.stratocanvas.animekit.core.designsystem.AnimeKitScreen
import com.stratocanvas.animekit.core.designsystem.AnimeKitTopAppBarSize

@Composable
fun UnresolvedScreen(onNavigateBack: () -> Unit) {
    AnimeKitScreen(
        title = "검토 필요",
        testTag = "unresolved",
        topAppBarSize = AnimeKitTopAppBarSize.Large,
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = { DisabledSelectionAction() },
    )
}

@Composable
fun UnresolvedClusterScreen(onNavigateBack: () -> Unit) {
    AnimeKitScreen(
        title = "검토 필요",
        testTag = "unresolved-cluster",
        navigationAction = AnimeKitNavigationAction.Back,
        onNavigateBack = onNavigateBack,
        actions = { DisabledSelectionAction() },
    )
}

@Composable
fun CharacterAssignmentScreen(
    onClose: () -> Unit,
    onAddCharacter: () -> Unit,
) {
    AnimeKitScreen(
        title = "캐릭터 선택",
        testTag = "character-assignment",
        navigationAction = AnimeKitNavigationAction.Close,
        onNavigateBack = onClose,
        actions = {
            IconButton(onClick = onAddCharacter) {
                Icon(
                    imageVector = Icons.Filled.Add,
                    contentDescription = "새로운 캐릭터",
                )
            }
        },
    )
}

@Composable
fun NewCharacterScreen(
    onCancel: () -> Unit,
    onConfirm: () -> Unit,
    isConfirmEnabled: Boolean = false,
) {
    AnimeKitScreen(
        title = "새로운 캐릭터",
        testTag = "new-character",
        navigationAction = AnimeKitNavigationAction.Close,
        onNavigateBack = onCancel,
        actions = {
            TextButton(
                onClick = onConfirm,
                enabled = isConfirmEnabled,
            ) {
                Text("확인")
            }
        },
    )
}

@Composable
private fun DisabledSelectionAction() {
    TextButton(
        onClick = {},
        enabled = false,
    ) {
        Text("선택")
    }
}
