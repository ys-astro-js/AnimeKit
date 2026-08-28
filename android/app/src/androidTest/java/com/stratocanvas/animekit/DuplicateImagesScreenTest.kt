package com.stratocanvas.animekit

import androidx.activity.ComponentActivity
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.feature.duplicates.DuplicateConfirmation
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesNotice
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesScreen
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesUiState
import com.stratocanvas.animekit.feature.duplicates.R as DuplicatesR
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class DuplicateImagesScreenTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun listShowsResolutionAndRequestsMerge() {
        var opened: Pair<String, String>? = null
        var mergeRequested: String? = null
        var confirmed = false
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(
                        groups = listOf(group()),
                        scanState = DuplicateScanState.Ready,
                    ),
                    onNavigateBack = {},
                    onRefresh = {},
                    onOpenPhoto = { groupId, photoId -> opened = groupId to photoId },
                    onRequestMerge = { groupId -> mergeRequested = groupId },
                    onConfirmDeletion = { confirmed = true },
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }

        composeRule.onNodeWithTag("duplicate-group-group-1").assertIsDisplayed()
        composeRule.onAllNodesWithText(
            composeRule.activity.getString(DuplicatesR.string.photo_resolution, 100, 100),
        ).assertCountEquals(2)
        composeRule.onAllNodesWithTag("duplicate-keeper-photo-1").assertCountEquals(0)
        composeRule.onNodeWithTag("duplicate-photo-photo-2").performClick()
        composeRule.runOnIdle { assertEquals("group-1" to "photo-2", opened) }

        composeRule.onNodeWithTag("duplicate-merge-group-1").performClick()
        composeRule.runOnIdle { assertEquals("group-1", mergeRequested) }
        assertEquals(false, confirmed)
    }

    @Test
    fun confirmationDialogConfirmsDeletion() {
        var confirmed = false
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(
                        groups = listOf(group()),
                        scanState = DuplicateScanState.Ready,
                        confirmation = DuplicateConfirmation(
                            groupId = "group-1",
                            keeperId = "photo-1",
                            expectedPhotoIds = setOf("photo-1", "photo-2"),
                        ),
                    ),
                    onNavigateBack = {},
                    onRefresh = {},
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = { confirmed = true },
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }

        composeRule.onNodeWithText(
            composeRule.activity.getString(DuplicatesR.string.merge_confirmation),
        ).assertIsDisplayed()
        composeRule.onNodeWithTag("duplicate-merge-confirm").assertIsDisplayed()
        composeRule.onNodeWithTag("duplicate-merge-confirm").performClick()
        composeRule.runOnIdle {
            assertEquals(true, confirmed)
        }
    }

    @Test
    fun emptyAndErrorStatesUseIosCopy() {
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(scanState = DuplicateScanState.Ready),
                    onNavigateBack = {},
                    onRefresh = {},
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = {},
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }
        composeRule.onNodeWithTag("duplicates-empty").assertIsDisplayed()
        composeRule.onNodeWithText(
            composeRule.activity.getString(DuplicatesR.string.duplicates_empty),
        ).assertIsDisplayed()
    }

    @Test
    fun failedScanShowsRetry() {
        var retried = false
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(scanState = DuplicateScanState.Failed),
                    onNavigateBack = {},
                    onRefresh = { retried = true },
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = {},
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }
        composeRule.onNodeWithTag("duplicates-error").assertIsDisplayed()
        composeRule.onNodeWithText(
            composeRule.activity.getString(DuplicatesR.string.duplicates_unavailable),
        ).assertIsDisplayed()
        composeRule.onNodeWithTag("duplicates-retry").performClick()
        composeRule.runOnIdle { assertEquals(true, retried) }
    }

    @Test
    fun missingIdentityDisablesMerge() {
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(
                        groups = listOf(group(canDeleteOriginals = false)),
                        scanState = DuplicateScanState.Ready,
                    ),
                    onNavigateBack = {},
                    onRefresh = {},
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = {},
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }
        composeRule.onNodeWithTag("duplicate-merge-group-1").assertIsNotEnabled()
    }

    @Test
    fun noticeIsShownAsASnackbar() {
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(
                        groups = listOf(group()),
                        scanState = DuplicateScanState.Ready,
                        notice = DuplicateImagesNotice.StaleGroup(1),
                    ),
                    onNavigateBack = {},
                    onRefresh = {},
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = {},
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }

        composeRule.onNodeWithText(
            composeRule.activity.getString(DuplicatesR.string.duplicates_changed),
        ).assertIsDisplayed()
    }

    @Test
    fun reversingPullToRefreshDoesNotCollapseAppBar() {
        var refreshed = false
        composeRule.setContent {
            AnimeKitTheme {
                DuplicateImagesScreen(
                    uiState = DuplicateImagesUiState(
                        groups = List(8) { index -> group(id = "group-$index") },
                        scanState = DuplicateScanState.Ready,
                    ),
                    onNavigateBack = {},
                    onRefresh = { refreshed = true },
                    onOpenPhoto = { _, _ -> },
                    onRequestMerge = {},
                    onConfirmDeletion = {},
                    onDismissConfirmation = {},
                    onPhotoAvailabilityChanged = { _, _ -> },
                )
            }
        }

        val firstGroup = composeRule.onNodeWithTag("duplicate-group-group-0")
        val initialTop = firstGroup.fetchSemanticsNode().boundsInRoot.top

        composeRule.onNodeWithTag("duplicates").performTouchInput {
            down(center)
            moveBy(Offset(0f, 96f))
            moveBy(Offset(0f, -48f))
            up()
        }
        composeRule.waitForIdle()

        val finalTop = firstGroup.fetchSemanticsNode().boundsInRoot.top
        assertEquals(initialTop, finalTop, 1f)
        assertEquals(false, refreshed)
    }

    private fun group(
        id: String = "group-1",
        canDeleteOriginals: Boolean = true,
    ): DuplicateGroupSummary {
        val photoIdPrefix = if (id == "group-1") "photo" else "photo-$id"
        val firstPhoto = photo("$photoIdPrefix-1")
        val secondPhoto = photo("$photoIdPrefix-2")
        return DuplicateGroupSummary(
            id = id,
            orderedPhotos = listOf(firstPhoto, secondPhoto),
            recommendedKeeper = firstPhoto,
            minimumSimilarity = 1f,
            canDeleteOriginals = canDeleteOriginals,
        )
    }

    private fun photo(id: String) = PhotoAsset(
        id = id,
        contentUri = "content://animekit/$id",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = 1,
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1,
        dateAddedMillis = 1,
        dateModifiedMillis = 1,
        availability = PhotoAvailability.Available,
    )
}
