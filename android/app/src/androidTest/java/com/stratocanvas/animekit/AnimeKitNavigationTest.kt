package com.stratocanvas.animekit

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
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
import org.junit.Rule
import org.junit.Test

class AnimeKitNavigationTest {
    @get:Rule
    val composeRule = createComposeRule()

    @Test
    fun deepMainStackRestoresAndNavigatesBack() {
        setRestorableContent(
            mainBackStack = listOf(
                AlbumsRoute,
                UnresolvedRoute,
                UnresolvedClusterRoute(clusterId = 1),
            ),
        )

        restoreStateAndAssert("unresolved-cluster")
        composeRule.onNodeWithContentDescription("뒤로 가기").performClick()
        composeRule.onNodeWithTag("unresolved").assertIsDisplayed()
        composeRule.onNodeWithContentDescription("뒤로 가기").performClick()
        composeRule.onNodeWithTag("albums").assertIsDisplayed()
    }

    @Test
    fun duplicateRouteRestores() {
        setRestorableContent(
            mainBackStack = listOf(AlbumsRoute, DuplicateImagesRoute),
        )

        restoreStateAndAssert("duplicates")
    }

    @Test
    fun characterRouteRestores() {
        setRestorableContent(
            mainBackStack = listOf(
                AlbumsRoute,
                CharacterDetailRoute(characterId = 2),
            ),
        )

        restoreStateAndAssert("character-detail")
    }

    @Test
    fun settingsModalRestores() {
        setRestorableContent(
            modalBackStack = listOf(NoModalRoute, SettingsRoute),
        )

        restoreStateAndAssert("settings")
    }

    @Test
    fun deepAnalysisModalRestoresAndNavigatesBack() {
        setRestorableContent(
            modalBackStack = listOf(
                NoModalRoute,
                AnalysisStatusRoute,
                AnalysisUnresolvedClusterRoute(clusterId = 3),
            ),
        )

        restoreStateAndAssert("analysis-unresolved-cluster")
        composeRule.onNodeWithContentDescription("뒤로 가기").performClick()
        composeRule.onNodeWithTag("analysis-status").assertIsDisplayed()
    }

    @Test
    fun deepCharacterAssignmentModalRestores() {
        setRestorableContent(
            modalBackStack = listOf(
                NoModalRoute,
                CharacterAssignmentRoute(selectionId = "selection-4"),
                NewCharacterRoute(selectionId = "selection-4"),
            ),
        )

        restoreStateAndAssert("new-character")
    }

    @Test
    fun photoViewerModalRestores() {
        setRestorableContent(
            modalBackStack = listOf(
                NoModalRoute,
                PhotoViewerRoute(photoId = "photo-5"),
            ),
        )

        restoreStateAndAssert("photo-viewer")
    }

    private lateinit var restorationTester: StateRestorationTester

    private fun setRestorableContent(
        mainBackStack: List<MainRoute> = listOf(AlbumsRoute),
        modalBackStack: List<ModalRoute> = listOf(NoModalRoute),
    ) {
        restorationTester = StateRestorationTester(composeRule)
        restorationTester.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialMainBackStack = mainBackStack,
                    initialModalBackStack = modalBackStack,
                )
            }
        }
    }

    private fun restoreStateAndAssert(expectedTag: String) {
        composeRule.onNodeWithTag(expectedTag).assertIsDisplayed()
        restorationTester.emulateSavedInstanceStateRestore()
        composeRule.onNodeWithTag(expectedTag).assertIsDisplayed()
    }
}
