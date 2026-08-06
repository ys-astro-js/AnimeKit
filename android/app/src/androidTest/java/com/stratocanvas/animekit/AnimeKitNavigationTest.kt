package com.stratocanvas.animekit

import androidx.activity.ComponentActivity
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.stratocanvas.animekit.core.designsystem.AnimeKitTheme
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import com.stratocanvas.animekit.feature.albums.R as AlbumsR
import com.stratocanvas.animekit.feature.albums.AlbumsUiState
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentPurpose
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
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
                UnresolvedClusterRoute(
                    sourceGroupId = "group-1",
                    anchorHeadIds = listOf("head-1"),
                ),
            ),
        )

        restoreStateAndAssert("unresolved-cluster")
        pressBackAndAssert("unresolved")
        pressBackAndAssert("albums")
    }

    @Test
    fun deepAnalysisBottomSheetRestoresAndNavigatesBack() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                AnalysisStatusRoute,
                AnalysisUnresolvedClusterRoute(clusterId = "group-3"),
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
                CharacterAssignmentRoute(
                    headIds = listOf("head-4"),
                    purpose = CharacterAssignmentPurpose.AddUnresolved,
                    sourceGroupId = "group-4",
                ),
                NewCharacterRoute(
                    headIds = listOf("head-4"),
                    purpose = CharacterAssignmentPurpose.AddUnresolved,
                    sourceGroupId = "group-4",
                ),
            ),
        )

        restoreStateAndAssert("new-character")
    }

    @Test
    fun characterAssignmentStaysOpenUntilMutationSucceeds() {
        var assignmentRequested = false
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        CharacterAssignmentRoute(
                            headIds = listOf("head-4"),
                            purpose = CharacterAssignmentPurpose.AddUnresolved,
                            sourceGroupId = "group-4",
                        ),
                    ),
                    albumsUiState = AlbumsUiState(
                        overview = AlbumsOverview(
                            characters = listOf(
                                CharacterAlbumSummary(
                                    id = 9,
                                    name = "아냐",
                                    photos = emptyList(),
                                    representativePhoto = null,
                                    representativeHeadBounds = null,
                                ),
                            ),
                            unresolvedGroupCount = 0,
                            duplicateGroupCount = 0,
                        ),
                    ),
                    onAssignUnresolvedGroup = { _, _, _ -> assignmentRequested = true },
                )
            }
        }

        composeRule.onNodeWithTag("assign-character-9").performClick()

        composeRule.runOnIdle { assertTrue(assignmentRequested) }
        composeRule.onNodeWithTag("character-assignment").assertIsDisplayed()
        composeRule.onNodeWithTag("character-assignment-toolbar").assertIsDisplayed()
    }

    @Test
    fun phaseSixSelectionActionsUseFloatingToolbars() {
        val selectedPhoto = photo("photo-1")
        val head = AlbumHeadSummary("head-1", selectedPhoto, HeadBounds(0f, 0f, 1f, 1f))
        val character = CharacterAlbumSummary(
            id = 9,
            name = "아냐",
            photos = listOf(selectedPhoto),
            representativePhoto = selectedPhoto,
            representativeHeadBounds = head.bounds,
            heads = listOf(head),
        )
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, CharacterDetailRoute(9)),
                    albumsUiState = AlbumsUiState(
                        overview = AlbumsOverview(
                            characters = listOf(character),
                            unresolvedGroupCount = 0,
                            duplicateGroupCount = 0,
                        ),
                    ),
                )
            }
        }

        composeRule.onNodeWithText(
            composeRule.activity.getString(AlbumsR.string.select_photos),
        ).performClick()
        composeRule.onNodeWithTag("character-selection-toolbar").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(AlbumsR.string.close_selection),
        ).assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(AlbumsR.string.change_character),
        ).assertIsNotEnabled()
        composeRule.onNodeWithTag("character-photo-photo-1").performClick()

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(AlbumsR.string.change_character),
        ).assertIsEnabled()
    }

    @Test
    fun unresolvedSelectionUsesFloatingToolbar() {
        val selectedPhoto = photo("photo-1")
        val head = AlbumHeadSummary("head-1", selectedPhoto, HeadBounds(0f, 0f, 1f, 1f))
        val unresolved = UnresolvedGroupSummary(
            id = "group-1",
            representative = head,
            members = listOf(head),
        )
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, UnresolvedRoute),
                    albumsUiState = AlbumsUiState(unresolvedGroups = listOf(unresolved)),
                )
            }
        }

        composeRule.onNodeWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.select_photos,
            ),
        ).performClick()
        composeRule.onNodeWithTag("unresolved-selection-toolbar").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.remove_from_review,
            ),
        ).assertIsNotEnabled()
        composeRule.onNodeWithTag("unresolved-group-group-1").performClick()

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.remove_from_review,
            ),
        ).assertIsEnabled()
    }

    @Test
    fun unresolvedClusterWithoutCharactersDisablesMoveAction() {
        val selectedPhoto = photo("photo-1")
        val head = AlbumHeadSummary("head-1", selectedPhoto, HeadBounds(0f, 0f, 1f, 1f))
        val unresolved = UnresolvedGroupSummary(
            id = "group-1",
            representative = head,
            members = listOf(head),
        )
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        UnresolvedClusterRoute(
                            sourceGroupId = unresolved.id,
                            anchorHeadIds = listOf(head.id),
                        ),
                    ),
                    albumsUiState = AlbumsUiState(unresolvedGroups = listOf(unresolved)),
                )
            }
        }

        composeRule.onNodeWithTag("unresolved-cluster-toolbar").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.move_character,
            ),
        ).assertIsNotEnabled()
    }

    @Test
    fun recommendedCharacterAcceptanceStaysInTopAppBar() {
        val selectedPhoto = photo("photo-1")
        val head = AlbumHeadSummary("head-1", selectedPhoto, HeadBounds(0f, 0f, 1f, 1f))
        val character = CharacterAlbumSummary(
            id = 9,
            name = "아냐",
            photos = emptyList(),
            representativePhoto = null,
            representativeHeadBounds = null,
        )
        val unresolved = UnresolvedGroupSummary(
            id = "group-1",
            representative = head,
            members = listOf(head),
            recommendedCharacterId = character.id,
            recommendedCharacterName = character.name,
            matchPercentage = 90,
        )
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        UnresolvedClusterRoute(
                            sourceGroupId = unresolved.id,
                            anchorHeadIds = listOf(head.id),
                        ),
                    ),
                    albumsUiState = AlbumsUiState(
                        overview = AlbumsOverview(
                            characters = listOf(character),
                            unresolvedGroupCount = 1,
                            duplicateGroupCount = 0,
                        ),
                        unresolvedGroups = listOf(unresolved),
                    ),
                )
            }
        }

        composeRule.onNodeWithTag("accept-suggestion-top-app-bar").assertIsDisplayed()
        composeRule.onNodeWithTag("unresolved-cluster-toolbar").assertIsDisplayed()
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

    @Test
    fun permissionReviewAndCharacterActionsOpenTheirRoutes() {
        var permissionInvoked = false
        var assignment: Pair<String, Long>? = null
        var mergedGroupId: String? = null
        val photo = photo("photo-1")
        val duplicatePhoto = photo("photo-2")
        val unresolved = UnresolvedGroupSummary(
            id = "group-1",
            representative = AlbumHeadSummary("head-1", photo, HeadBounds(0f, 0f, 1f, 1f)),
            members = listOf(
                AlbumHeadSummary("head-1", photo, HeadBounds(0f, 0f, 1f, 1f)),
            ),
        )
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = AlbumsUiState(
                        overview = AlbumsOverview(
                            characters = listOf(
                                CharacterAlbumSummary(
                                    id = 9,
                                    name = "아냐",
                                    photos = emptyList(),
                                    representativePhoto = null,
                                    representativeHeadBounds = null,
                                ),
                            ),
                            unresolvedGroupCount = 1,
                            duplicateGroupCount = 1,
                        ),
                        mediaStatus = MediaLibraryStatus.Ready,
                        permission = PhotoLibraryAccess.Denied,
                        unresolvedGroups = listOf(unresolved),
                        duplicateGroups = listOf(
                            DuplicateGroupSummary(
                                id = "duplicate-1",
                                photos = listOf(photo, duplicatePhoto),
                                recommendedKeeper = photo,
                            ),
                        ),
                    ),
                    onRequestPhotoAccess = { permissionInvoked = true },
                    onAssignUnresolvedGroup = { groupId, characterId, onSuccess ->
                        assignment = groupId to characterId
                        onSuccess()
                    },
                    onMergeDuplicateGroup = { groupId -> mergedGroupId = groupId },
                )
            }
        }

        composeRule.onNodeWithText(composeRule.activity.getString(AlbumsR.string.allow_photo_access))
            .performClick()
        composeRule.runOnIdle { assertTrue(permissionInvoked) }

        composeRule.onNodeWithTag("unresolved-review-row").performClick()
        composeRule.onNodeWithTag("unresolved").assertIsDisplayed()
        composeRule.onNodeWithTag("unresolved-group-group-1").performClick()
        composeRule.onNodeWithTag("unresolved-cluster").assertIsDisplayed()
        composeRule.onNodeWithTag("unresolved-cluster-toolbar").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.move_character,
            ),
        ).performClick()
        composeRule.onNodeWithTag("assign-character-9").performClick()
        composeRule.runOnIdle { assertTrue(assignment == ("group-1" to 9L)) }
        composeRule.onNodeWithTag("unresolved").assertIsDisplayed()
        pressBackAndAssert("albums")

        composeRule.onNodeWithTag("duplicate-review-row").performClick()
        composeRule.onNodeWithTag("duplicates").assertIsDisplayed()
        composeRule.onNodeWithTag("duplicate-group-duplicate-1").assertIsDisplayed()
        composeRule.onNodeWithText(composeRule.activity.getString(
            com.stratocanvas.animekit.feature.duplicates.R.string.merge_duplicates,
        )).performClick()
        composeRule.runOnIdle { assertTrue(mergedGroupId == "duplicate-1") }
        pressBackAndAssert("albums")

        composeRule.onNodeWithTag("character-card-9").performClick()
        composeRule.onNodeWithTag("character-detail").assertIsDisplayed()
    }

    @Test
    fun cachedCharactersStayVisibleDuringInitialSync() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = AlbumsUiState(
                        overview = AlbumsOverview(
                            characters = listOf(
                                CharacterAlbumSummary(
                                    id = 9,
                                    name = "아냐",
                                    photos = emptyList(),
                                    representativePhoto = null,
                                    representativeHeadBounds = null,
                                ),
                            ),
                            unresolvedGroupCount = 0,
                            duplicateGroupCount = 0,
                        ),
                        mediaStatus = MediaLibraryStatus.InitialSyncing,
                        permission = PhotoLibraryAccess.Full,
                    ),
                )
            }
        }

        composeRule.onNodeWithTag("character-card-9").assertIsDisplayed()
    }

    @Test
    fun albumsRouteReflectsStateUpdates() {
        val albumsState = mutableStateOf(AlbumsUiState())
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = albumsState.value,
                )
            }
        }

        composeRule.runOnIdle {
            albumsState.value = AlbumsUiState(
                mediaStatus = MediaLibraryStatus.Ready,
                permission = PhotoLibraryAccess.Full,
            )
        }

        composeRule.onNodeWithTag("albums-empty").assertIsDisplayed()
    }

    @Test
    fun analysisToolbarOpensStatusSheet() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = AlbumsUiState(
                        mediaStatus = MediaLibraryStatus.Ready,
                        permission = PhotoLibraryAccess.Full,
                        analysisRun = analysisRun(),
                        isAnalysisToolbarVisible = true,
                    ),
                )
            }
        }

        composeRule.onNodeWithTag("analysis-toolbar").assertIsDisplayed()
        composeRule.onNodeWithText(composeRule.activity.getString(AlbumsR.string.analysis_running))
            .performClick()

        composeRule.onNodeWithTag("analysis-status").assertIsDisplayed()
    }

    @Test
    fun completedAnalysisToolbarShowsCompletionIcon() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = AlbumsUiState(
                        mediaStatus = MediaLibraryStatus.Ready,
                        permission = PhotoLibraryAccess.Full,
                        analysisRun = analysisRun().copy(state = AnalysisRunState.Completed),
                        isAnalysisToolbarVisible = true,
                    ),
                )
            }
        }

        composeRule.onNodeWithTag("analysis-completed-icon").assertIsDisplayed()
    }

    @Test
    fun completedAnalysisShowsRegisteredCharacterResults() {
        val analysisPhoto = photo("analysis-photo").copy(analysisRunId = "run-1")
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, AnalysisStatusRoute),
                    albumsUiState = AlbumsUiState(
                        analysisRun = analysisRun().copy(state = AnalysisRunState.Completed),
                        analysisCharacters = listOf(
                            CharacterAlbumSummary(
                                id = 9,
                                name = "아냐",
                                photos = listOf(analysisPhoto),
                                representativePhoto = analysisPhoto,
                                representativeHeadBounds = HeadBounds(0f, 0f, 1f, 1f),
                                heads = listOf(
                                    AlbumHeadSummary(
                                        id = "analysis-head",
                                        photo = analysisPhoto,
                                        bounds = HeadBounds(0f, 0f, 1f, 1f),
                                    ),
                                ),
                            ),
                        ),
                    ),
                )
            }
        }

        composeRule.onNodeWithTag("analysis-completed-icon").assertIsDisplayed()
        composeRule.onNodeWithTag("analysis-character-9").assertIsDisplayed()
    }

    private fun analysisRun() = AnalysisRun(
        id = "run-1",
        revision = "revision",
        state = AnalysisRunState.Running,
        createdAtMillis = 1,
        startedAtMillis = 2,
        finishedAtMillis = null,
        totalPhotos = 4,
        succeededPhotos = 2,
        failedPhotos = 1,
        currentPhotoId = null,
        lastFailureKind = null,
        lastError = null,
        affectedCharacterIds = emptySet(),
    )

    private fun photo(id: String) = PhotoAsset(
        id = id,
        contentUri = "content://animekit/$id",
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = null,
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = null,
        dateAddedMillis = 1,
        dateModifiedMillis = null,
        availability = PhotoAvailability.Available,
    )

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
