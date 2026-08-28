package com.stratocanvas.animekit

import androidx.activity.ComponentActivity
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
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
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesUiState
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnalysisStatusRoute
import com.stratocanvas.animekit.navigation.AnalysisUnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentRoute
import com.stratocanvas.animekit.navigation.CharacterAssignmentPurpose
import com.stratocanvas.animekit.navigation.NewCharacterRoute
import com.stratocanvas.animekit.navigation.CharacterDetailRoute
import com.stratocanvas.animekit.navigation.DuplicateImagesRoute
import com.stratocanvas.animekit.navigation.PhotoViewerRoute
import com.stratocanvas.animekit.navigation.PhotoViewerSource
import com.stratocanvas.animekit.navigation.UnresolvedClusterRoute
import com.stratocanvas.animekit.navigation.UnresolvedRoute
import org.junit.Rule
import org.junit.Assert.assertEquals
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
    fun duplicateImagesScreenRestoresAndNavigatesBack() {
        val first = photo("photo-1").copy(mediaStoreVolume = "external", mediaStoreId = 1)
        val second = photo("photo-2").copy(mediaStoreVolume = "external", mediaStoreId = 2)
        setRestorableContent(
            backStack = listOf(AlbumsRoute, DuplicateImagesRoute),
            duplicatesUiState = DuplicateImagesUiState(
                groups = listOf(
                    DuplicateGroupSummary(
                        id = "duplicate-1",
                        orderedPhotos = listOf(first, second),
                        recommendedKeeper = first,
                        minimumSimilarity = 1f,
                        canDeleteOriginals = true,
                    ),
                ),
            ),
        )

        restoreStateAndAssert("duplicates")
        composeRule.onNodeWithTag("duplicate-group-duplicate-1").assertIsDisplayed()
        composeRule.onAllNodesWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.duplicates.R.string.photo_resolution,
                100,
                100,
            ),
        ).assertCountEquals(2)
        pressBackAndAssert("albums")
    }

    @Test
    fun characterAssignmentButtonsStayVisibleWhilePartiallyExpanded() {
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

        composeRule.onNodeWithTag("character-assignment").assertIsDisplayed()
        composeRule.onNodeWithTag("character-assignment-actions").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.add_character,
            ),
        ).assertIsDisplayed()
        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.sort_similarity,
            ),
        ).assertIsDisplayed().performClick()
        composeRule.onNodeWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.sort_alphabetical,
            ),
        ).assertIsDisplayed().performClick()
        val assignmentBounds = composeRule.onNodeWithTag("character-assignment")
            .getUnclippedBoundsInRoot()
        val assignmentHeight = assignmentBounds.bottom - assignmentBounds.top
        assertTrue(assignmentBounds.top >= assignmentHeight / 2)
        val actionBounds = composeRule.onNodeWithTag("character-assignment-actions")
            .getUnclippedBoundsInRoot()
        val initiallyVisibleBottom = assignmentBounds.top + assignmentHeight / 2
        assertTrue(actionBounds.bottom <= initiallyVisibleBottom)

        composeRule.onNodeWithTag("assign-character-9").performClick()

        composeRule.runOnIdle { assertTrue(assignmentRequested) }
        composeRule.onNodeWithTag("character-assignment").assertIsDisplayed()
    }

    @Test
    fun characterSelectionOpensReassignmentSheetWithVisibleActions() {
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

        composeRule.onNodeWithTag("character-photo-photo-1").performTouchInput { longClick() }

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(AlbumsR.string.change_character),
        ).assertIsEnabled().performClick()

        composeRule.onNodeWithTag("character-assignment").assertIsDisplayed()
        composeRule.onNodeWithTag("character-assignment-actions").assertIsDisplayed()
        val addButton = composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.add_character,
            ),
        ).assertIsDisplayed()
        val sortButton = composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.sort_similarity,
            ),
        ).assertIsDisplayed()
        val unregisterButton = composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.unregister_character,
            ),
        ).assertIsDisplayed()
        val assignmentBounds = composeRule.onNodeWithTag("character-assignment")
            .getUnclippedBoundsInRoot()
        val titleBounds = composeRule.onNodeWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.character_assignment_title,
            ),
        ).getUnclippedBoundsInRoot()
        val sortBounds = sortButton.getUnclippedBoundsInRoot()
        val unregisterBounds = unregisterButton.getUnclippedBoundsInRoot()
        val addBounds = addButton.getUnclippedBoundsInRoot()
        assertTrue(sortBounds.left < unregisterBounds.left)
        assertTrue(unregisterBounds.left < addBounds.left)
        assertEquals(
            titleBounds.left - assignmentBounds.left,
            assignmentBounds.right - addBounds.right,
        )

        addButton.performClick()
        composeRule.onNodeWithTag("new-character").assertIsDisplayed()
    }

    @Test
    fun characterDetailShowsNameOnceAndPhotoCountInAppBar() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, CharacterDetailRoute(9)),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onAllNodesWithText("아냐").assertCountEquals(1)
        composeRule.onNodeWithText(
            composeRule.activity.getString(AlbumsR.string.character_item_count, 2),
        ).assertIsDisplayed()
    }

    @Test
    fun unresolvedSelectionEnablesRemovalAfterSelection() {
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

        composeRule.onNodeWithTag("unresolved-group-group-1").performTouchInput { longClick() }

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.review.R.string.remove_from_review,
            ),
        ).assertIsEnabled()
    }

    @Test
    fun unresolvedLongPressSelectsThePressedItemInsteadOfTheFollowingRow() {
        val groups = List(3) { index ->
            val itemNumber = index + 1
            val asset = photo("photo-$itemNumber")
            val head = AlbumHeadSummary(
                id = "head-$itemNumber",
                photo = asset,
                bounds = HeadBounds(0f, 0f, 1f, 1f),
            )
            UnresolvedGroupSummary(
                id = "group-$itemNumber",
                representative = head,
                members = listOf(head),
            )
        }
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, UnresolvedRoute),
                    albumsUiState = AlbumsUiState(unresolvedGroups = groups),
                )
            }
        }

        composeRule.onNodeWithTag("unresolved-group-group-1").performTouchInput { longClick() }

        composeRule.onNodeWithTag("unresolved-group-group-1").assertIsOn()
        composeRule.onNodeWithTag("unresolved-group-group-3").assertIsOff()
    }

    @Test
    fun unresolvedLongPressDragContinuesSelectingAfterSelectionModeRecomposes() {
        val groups = List(3) { index ->
            val itemNumber = index + 1
            val asset = photo("drag-photo-$itemNumber")
            val head = AlbumHeadSummary(
                id = "drag-head-$itemNumber",
                photo = asset,
                bounds = HeadBounds(0f, 0f, 1f, 1f),
            )
            UnresolvedGroupSummary(
                id = "drag-group-$itemNumber",
                representative = head,
                members = listOf(head),
            )
        }
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, UnresolvedRoute),
                    albumsUiState = AlbumsUiState(unresolvedGroups = groups),
                )
            }
        }

        composeRule.onNodeWithTag("unresolved-group-drag-group-1").performTouchInput {
            down(center)
            moveTo(
                position = center,
                delayMillis = viewConfiguration.longPressTimeoutMillis + 100,
            )
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("unresolved-group-drag-group-1").assertIsOn()

        val startBounds = composeRule.onNodeWithTag("unresolved-group-drag-group-1")
            .fetchSemanticsNode()
            .boundsInRoot
        val targetBounds = composeRule.onNodeWithTag("unresolved-group-drag-group-3")
            .fetchSemanticsNode()
            .boundsInRoot
        composeRule.onNodeWithTag("unresolved-group-drag-group-1").performTouchInput {
            moveTo(targetBounds.center - startBounds.topLeft)
            up()
        }

        composeRule.onNodeWithTag("unresolved-group-drag-group-1").assertIsOn()
        composeRule.onNodeWithTag("unresolved-group-drag-group-3").assertIsOn()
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
                    ),
                    duplicatesUiState = DuplicateImagesUiState(
                        groups = listOf(
                            DuplicateGroupSummary(
                                id = "duplicate-1",
                                orderedPhotos = listOf(photo, duplicatePhoto),
                                recommendedKeeper = photo,
                                minimumSimilarity = 1f,
                                canDeleteOriginals = true,
                            ),
                        ),
                    ),
                    onRequestPhotoAccess = { permissionInvoked = true },
                    onAssignUnresolvedGroup = { groupId, characterId, onSuccess ->
                        assignment = groupId to characterId
                        onSuccess()
                    },
                    onRequestDuplicateMerge = { groupId -> mergedGroupId = groupId },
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
    fun duplicateEntryIsHiddenWhenNoGroupsExist() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute),
                    albumsUiState = AlbumsUiState(
                        mediaStatus = MediaLibraryStatus.Ready,
                    ),
                )
            }
        }

        composeRule.onAllNodesWithTag("duplicate-review-row").assertCountEquals(0)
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

    @Test
    fun characterGridTapOpensPhotoViewer() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, CharacterDetailRoute(9)),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onNodeWithTag("character-photo-photo-1").performClick()

        composeRule.onNodeWithTag("photo-viewer").assertIsDisplayed()
        composeRule.onNodeWithTag("viewer-position").assertTextEquals("1/2")
    }

    @Test
    fun characterSelectionTapDoesNotOpenPhotoViewer() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(AlbumsRoute, CharacterDetailRoute(9)),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onNodeWithTag("character-photo-photo-1").performTouchInput { longClick() }
        composeRule.onNodeWithTag("character-photo-photo-2").performClick()

        composeRule.onAllNodesWithTag("photo-viewer").assertCountEquals(0)
        composeRule.onNodeWithTag("character-photo-photo-2").assertIsOn()
    }

    @Test
    fun photoViewerPagerSwipeUpdatesPositionSemantics() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Character(9),
                            initialItemId = "photo-1",
                        ),
                    ),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onNodeWithTag("viewer-position").assertTextEquals("1/2")
        composeRule.onNodeWithTag("photo-viewer-page-photo-1").performTouchInput { swipeLeft() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("viewer-position").assertTextEquals("2/2")
    }

    @Test
    fun photoViewerSingleTapTogglesChrome() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Character(9),
                            initialItemId = "photo-1",
                        ),
                    ),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onNodeWithTag("viewer-chrome-top").assertIsDisplayed()
        composeRule.onNodeWithTag("photo-viewer-page-photo-1").performClick()
        composeRule.onAllNodesWithTag("viewer-chrome-top").assertCountEquals(0)
        composeRule.onNodeWithTag("photo-viewer-page-photo-1").performClick()
        composeRule.onNodeWithTag("viewer-chrome-top").assertIsDisplayed()
    }

    @Test
    fun photoViewerRestoresAfterAssignmentSheetCloses() {
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Character(9),
                            initialItemId = "photo-1",
                        ),
                    ),
                    albumsUiState = characterAlbumState(),
                )
            }
        }

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.viewer.R.string.change_character,
            ),
        ).performClick()
        composeRule.onNodeWithTag("character-assignment").assertIsDisplayed()
        pressBackAndAssert("photo-viewer")
    }

    @Test
    fun photoViewerMovesToAdjacentItemWhenCurrentItemLeavesSource() {
        val albumsState = mutableStateOf(characterAlbumState())
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Character(9),
                            initialItemId = "photo-1",
                        ),
                    ),
                    albumsUiState = albumsState.value,
                )
            }
        }

        composeRule.onNodeWithTag("viewer-position").assertTextEquals("1/2")
        composeRule.runOnIdle {
            val remaining = photo("photo-2")
            albumsState.value = characterAlbumState(
                photos = listOf(remaining),
                heads = listOf(AlbumHeadSummary("head-2", remaining, HeadBounds(0f, 0f, 1f, 1f))),
            )
        }
        composeRule.onNodeWithTag("viewer-position").assertTextEquals("1/1")
        composeRule.onNodeWithTag("photo-viewer-page-photo-2").assertIsDisplayed()
    }

    @Test
    fun photoViewerDeleteDialogCancelDoesNotRequestDeletion() {
        var deletionRequests = 0
        composeRule.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = listOf(
                        AlbumsRoute,
                        PhotoViewerRoute(
                            source = PhotoViewerSource.Character(9),
                            initialItemId = "photo-1",
                        ),
                    ),
                    albumsUiState = characterAlbumState(),
                    onRequestOriginalDeletion = { deletionRequests += 1 },
                )
            }
        }

        composeRule.onNodeWithContentDescription(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.viewer.R.string.delete,
            ),
        ).performClick()
        composeRule.onNodeWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.viewer.R.string.confirm_remove_or_delete,
            ),
        ).assertIsDisplayed()
        composeRule.onNodeWithText(
            composeRule.activity.getString(
                com.stratocanvas.animekit.feature.viewer.R.string.cancel,
            ),
        ).performClick()

        composeRule.onNodeWithTag("photo-viewer").assertIsDisplayed()
        composeRule.onNodeWithTag("photo-viewer-page-photo-1").assertIsDisplayed()
        composeRule.runOnIdle { assertEquals(0, deletionRequests) }
    }

    @Test
    fun photoViewerBackStackRestoresSourceAndCurrentItem() {
        setRestorableContent(
            backStack = listOf(
                AlbumsRoute,
                CharacterDetailRoute(9),
                PhotoViewerRoute(
                    source = PhotoViewerSource.Character(9),
                    initialItemId = "photo-1",
                ),
            ),
            albumsUiState = characterAlbumState(),
        )

        composeRule.onNodeWithTag("photo-viewer-page-photo-1").performTouchInput { swipeLeft() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("viewer-position").assertTextEquals("2/2")
        restorationTester.emulateSavedInstanceStateRestore()
        composeRule.onNodeWithTag("photo-viewer").assertIsDisplayed()
        composeRule.onNodeWithTag("viewer-position").assertTextEquals("2/2")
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
        albumsUiState: AlbumsUiState = AlbumsUiState(),
        duplicatesUiState: DuplicateImagesUiState = DuplicateImagesUiState(),
    ) {
        restorationTester = StateRestorationTester(composeRule)
        restorationTester.setContent {
            AnimeKitTheme {
                AnimeKitNavigation(
                    initialBackStack = backStack,
                    albumsUiState = albumsUiState,
                    duplicatesUiState = duplicatesUiState,
                )
            }
        }
    }

    private fun characterAlbumState(
        photos: List<PhotoAsset> = listOf(photo("photo-1"), photo("photo-2")),
        heads: List<AlbumHeadSummary> = photos.mapIndexed { index, asset ->
            AlbumHeadSummary("head-${index + 1}", asset, HeadBounds(0f, 0f, 1f, 1f))
        },
    ): AlbumsUiState {
        val representative = photos.first()
        return AlbumsUiState(
            overview = AlbumsOverview(
                characters = listOf(
                    CharacterAlbumSummary(
                        id = 9,
                        name = "아냐",
                        photos = photos,
                        representativePhoto = representative,
                        representativeHeadBounds = HeadBounds(0f, 0f, 1f, 1f),
                        heads = heads,
                    ),
                ),
                unresolvedGroupCount = 0,
                duplicateGroupCount = 0,
            ),
        )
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
