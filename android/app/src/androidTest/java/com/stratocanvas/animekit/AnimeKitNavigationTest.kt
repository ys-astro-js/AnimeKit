package com.stratocanvas.animekit

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.feature.albums.R as AlbumsR
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.SettingsRoute
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute
import org.junit.Rule
import org.junit.Assert.assertTrue
import org.junit.Test

class AnimeKitNavigationTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun deepMainStackRestoresAndNavigatesBack() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                UnresolvedRoute,
                UnresolvedClusterRoute(clusterId = 1),
            ),
        )

        restoreStateAndAssert("unresolved-cluster")
        pressBackAndAssert("unresolved")
        pressBackAndAssert("albums")
    }

    @Test
    fun duplicateRouteRestores() {
        setRestorableContent(
            backStack = listOf(AlbumsRoute, DuplicateImagesRoute),
        )

        restoreStateAndAssert("duplicates")
    }

    @Test
    fun characterRouteRestores() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                CharacterDetailRoute(characterId = 2),
            ),
        )

        restoreStateAndAssert("character-detail")
    }

    @Test
    fun settingsBottomSheetRestores() {
        setRestorableContent(
            backStack = listOf(AlbumsRoute, SettingsRoute),
        )

        restoreStateAndAssert("settings")
    }

    @Test
    fun deepAnalysisBottomSheetRestoresAndNavigatesBack() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                AnalysisStatusRoute,
                AnalysisUnresolvedClusterRoute(clusterId = 3),
            ),
        )

        restoreStateAndAssert("analysis-unresolved-cluster")
        pressBackAndAssert("analysis-status")
    }

    @Test
    fun deepCharacterAssignmentBottomSheetRestores() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                CharacterAssignmentRoute(selectionId = "selection-4"),
                NewCharacterRoute(selectionId = "selection-4"),
            ),
        )

        restoreStateAndAssert("new-character")
    }

    @Test
    fun photoViewerBottomSheetRestores() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                PhotoViewerRoute(photoId = "photo-5"),
            ),
        )

        restoreStateAndAssert("photo-viewer")
    }

    @Test
    fun addPhotosActionInvokesInjectedCallback() {
        var invoked = false
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    onAddPhotos = { invoked = true },
                )
            }
        }
        val description = composeRule.activity.getString(AlbumsR.string.add_photos)

        composeRule.onNodeWithContentDescription(description).performClick()

        composeRule.runOnIdle { assertTrue(invoked) }
    }

    private lateinit var restorationTester: StateRestorationTester

    private fun setRestorableContent(
        backStack: List<AnimeKitRoute> = listOf(AlbumsRoute),
    ) {
        restorationTester = StateRestorationTester(composeRule)
        restorationTester.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(initialBackStack = backStack)
            }
        }
    }

    private fun restoreStateAndAssert(expectedTag: String) {
        composeRule.onNodeWithTag(expectedTag).assertIsDisplayed()
        restorationTester.emulateSavedInstanceStateRestore()
        composeRule.onNodeWithTag(expectedTag).assertIsDisplayed()
    }

    private fun pressBackAndAssert(expectedTag: String) {
        composeRule.runOnUiThread {
            composeRule.activity.onBackPressedDispatcher.onBackPressed()
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(expectedTag).assertIsDisplayed()
    }
}
