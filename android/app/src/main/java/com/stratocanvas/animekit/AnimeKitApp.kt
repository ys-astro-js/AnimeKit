package com.stratocanvas.animekit

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.ui.NavDisplay
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.feature.albums.AlbumsScreen
import com.stratocanvas.animekit.feature.albums.CharacterDetailScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisStatusScreen
import com.stratocanvas.animekit.feature.analysis.AnalysisUnresolvedClusterScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesScreen
import com.stratocanvas.animekit.feature.review.CharacterAssignmentScreen
import com.stratocanvas.animekit.feature.review.NewCharacterScreen
import com.stratocanvas.animekit.feature.review.UnresolvedClusterScreen
import com.stratocanvas.animekit.feature.review.UnresolvedScreen
import com.stratocanvas.animekit.feature.settings.SettingsScreen
import com.stratocanvas.animekit.feature.viewer.PhotoViewerScreen
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.MainRoute
import com.stratocanvas.animekit.navigation.ModalRoute
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.NoModalRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.SettingsRoute
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute

@Composable
fun AnimeKitApp(appContainer: AppContainer = DefaultAppContainer()) {
    AnimeKitTheme {
        AnimeKitNavigation(
            initialMainBackStack = appContainer.initialMainBackStack,
            initialModalBackStack = appContainer.initialModalBackStack,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AnimeKitNavigation(
    initialMainBackStack: List<MainRoute>,
    initialModalBackStack: List<ModalRoute>,
) {
    require(initialMainBackStack.isNotEmpty())
    require(initialModalBackStack.isNotEmpty())

    val mainBackStack = rememberNavBackStack(*initialMainBackStack.toTypedArray())
    val modalBackStack = rememberNavBackStack(*initialModalBackStack.toTypedArray())

    Box(modifier = Modifier.fillMaxSize()) {
        NavDisplay(
            backStack = mainBackStack,
            onBack = { mainBackStack.popRoute() },
            entryProvider = { key ->
                mainEntry(
                    key = key,
                    onBack = { mainBackStack.popRoute() },
                    onShowModal = { route -> modalBackStack.showModal(route) },
                )
            },
        )

        if (modalBackStack.lastOrNull() != NoModalRoute) {
            ModalBottomSheet(
                onDismissRequest = { modalBackStack.dismissModal() },
            ) {
                NavDisplay(
                    backStack = modalBackStack,
                    modifier = Modifier.fillMaxHeight(),
                    onBack = { modalBackStack.popModalRoute() },
                    entryProvider = { key ->
                        modalEntry(
                            key = key,
                            onBack = { modalBackStack.popModalRoute() },
                            onDismiss = { modalBackStack.dismissModal() },
                            onNavigate = { route -> modalBackStack.add(route) },
                        )
                    },
                )
            }
        }
    }
}

private fun mainEntry(
    key: NavKey,
    onBack: () -> Unit,
    onShowModal: (ModalRoute) -> Unit,
): NavEntry<NavKey> = when (key) {
    AlbumsRoute -> NavEntry(key) {
        AlbumsScreen(
            onOpenSettings = { onShowModal(SettingsRoute) },
            onAddPhotos = {},
        )
    }

    UnresolvedRoute -> NavEntry(key) {
        UnresolvedScreen(onNavigateBack = onBack)
    }

    is UnresolvedClusterRoute -> NavEntry(key) {
        UnresolvedClusterScreen(onNavigateBack = onBack)
    }

    DuplicateImagesRoute -> NavEntry(key) {
        DuplicateImagesScreen(onNavigateBack = onBack)
    }

    is CharacterDetailRoute -> NavEntry(key) {
        CharacterDetailScreen(onNavigateBack = onBack)
    }

    else -> unknownRoute(key)
}

private fun modalEntry(
    key: NavKey,
    onBack: () -> Unit,
    onDismiss: () -> Unit,
    onNavigate: (ModalRoute) -> Unit,
): NavEntry<NavKey> = when (key) {
    NoModalRoute -> NavEntry(key) { Box(Modifier.fillMaxSize()) }
    SettingsRoute -> NavEntry(key) { SettingsScreen(onClose = onDismiss) }
    AnalysisStatusRoute -> NavEntry(key) { AnalysisStatusScreen(onClose = onDismiss) }
    is AnalysisUnresolvedClusterRoute -> NavEntry(key) {
        AnalysisUnresolvedClusterScreen(onNavigateBack = onBack)
    }

    is CharacterAssignmentRoute -> NavEntry(key) {
        CharacterAssignmentScreen(
            onClose = onDismiss,
            onAddCharacter = { onNavigate(NewCharacterRoute(key.selectionId)) },
        )
    }

    is NewCharacterRoute -> NavEntry(key) {
        NewCharacterScreen(
            onCancel = onBack,
            onConfirm = onDismiss,
        )
    }

    is PhotoViewerRoute -> NavEntry(key) { PhotoViewerScreen(onClose = onDismiss) }
    else -> unknownRoute(key)
}

private fun unknownRoute(key: NavKey): Nothing = error("Unknown route: $key")

private fun MutableList<NavKey>.popRoute() {
    if (size > 1) removeAt(lastIndex)
}

private fun MutableList<NavKey>.showModal(route: ModalRoute) {
    dismissModal()
    add(route)
}

private fun MutableList<NavKey>.popModalRoute() {
    if (size > 2) {
        removeAt(lastIndex)
    } else {
        dismissModal()
    }
}

private fun MutableList<NavKey>.dismissModal() {
    while (size > 1) removeAt(lastIndex)
}
