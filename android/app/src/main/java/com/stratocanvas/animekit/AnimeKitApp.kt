package com.stratocanvas.animekit

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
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
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.BottomSheetPresentation
import com.stratocanvas.animekit.navigation.BottomSheetSceneStrategy
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.SettingsRoute
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute

@Composable
fun AnimeKitApp(appContainer: AppContainer = DefaultAppContainer()) {
    AnimeKitTheme {
        AnimeKitNavigation(initialBackStack = appContainer.initialBackStack)
    }
}

@Composable
internal fun AnimeKitNavigation(initialBackStack: List<AnimeKitRoute>) {
    require(initialBackStack.isNotEmpty())

    val backStack = rememberNavBackStack(*initialBackStack.toTypedArray())
    val bottomSheetSceneStrategy = remember { BottomSheetSceneStrategy<NavKey>() }

    NavDisplay(
        backStack = backStack,
        onBack = { backStack.popRoute() },
        sceneStrategies = listOf(bottomSheetSceneStrategy),
        entryProvider = { key ->
            animeKitEntry(
                key = key,
                onBack = { backStack.popRoute() },
                onNavigate = { route -> backStack.add(route) },
            )
        },
    )
}

private fun animeKitEntry(
    key: NavKey,
    onBack: () -> Unit,
    onNavigate: (NavKey) -> Unit,
): NavEntry<NavKey> = when (key) {
    AlbumsRoute -> NavEntry(key) {
        AlbumsScreen(
            onOpenSettings = { onNavigate(SettingsRoute) },
            onAddPhotos = null,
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

    SettingsRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        SettingsScreen()
    }

    AnalysisStatusRoute -> bottomSheetEntry(key, BottomSheetPresentation.Expanded) {
        AnalysisStatusScreen()
    }

    is AnalysisUnresolvedClusterRoute -> bottomSheetEntry(
        key,
        BottomSheetPresentation.Expanded,
    ) {
        AnalysisUnresolvedClusterScreen()
    }

    is CharacterAssignmentRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        CharacterAssignmentScreen(
            onAddCharacter = { onNavigate(NewCharacterRoute(key.selectionId)) },
        )
    }

    is NewCharacterRoute -> bottomSheetEntry(key, BottomSheetPresentation.Flexible) {
        NewCharacterScreen()
    }

    is PhotoViewerRoute -> bottomSheetEntry(key, BottomSheetPresentation.Expanded) {
        PhotoViewerScreen()
    }

    else -> error("Unsupported navigation key: $key")
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
private fun bottomSheetEntry(
    key: NavKey,
    presentation: BottomSheetPresentation,
    content: @Composable () -> Unit,
): NavEntry<NavKey> = NavEntry(
    key = key,
    metadata = BottomSheetSceneStrategy.bottomSheet(presentation),
) {
    content()
}

private fun MutableList<NavKey>.popRoute() {
    if (size > 1) removeAt(lastIndex)
}
