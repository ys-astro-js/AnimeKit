package com.stratocanvas.animekit.feature.albums

import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.CharacterRanking
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CharacterDetailViewModelTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setMainDispatcher() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun resetMainDispatcher() {
        Dispatchers.resetMain()
    }

    @Test
    fun reviewRefreshFailureRemainsVisibleAfterChangedMutation() = runTest(dispatcher) {
        val organization = FakeCharacterOrganization().apply {
            renameResult = CharacterMutationResult.ChangedWithReviewRefreshFailure(
                changedHeadIds = emptySet(),
                characterId = 7,
                message = "refresh failed",
            )
        }
        val viewModel = CharacterDetailViewModel(7, DetailAlbumsRepository(), organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }

        viewModel.rename("새 이름")
        advanceUntilIdle()

        val notice = viewModel.uiState.value.notice
        assertTrue(notice is CharacterDetailNotice.ReviewRefreshFailed)
        notice as CharacterDetailNotice.ReviewRefreshFailed
        assertEquals("refresh failed", notice.message)
        assertFalse(viewModel.uiState.value.isBusy)
    }

    @Test
    fun busyMutationRejectsDuplicateRequests() = runTest(dispatcher) {
        val gate = CompletableDeferred<Unit>()
        val organization = FakeCharacterOrganization().apply { renameGate = gate }
        val viewModel = CharacterDetailViewModel(7, DetailAlbumsRepository(), organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }

        viewModel.rename("첫 번째")
        viewModel.rename("두 번째")
        advanceUntilIdle()
        assertEquals(1, organization.renameCalls)

        gate.complete(Unit)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.notice is CharacterDetailNotice.Succeeded)
    }

    @Test
    fun missingSelectedHeadProducesStaleNotice() = runTest(dispatcher) {
        val viewModel = CharacterDetailViewModel(
            7,
            DetailAlbumsRepository(),
            FakeCharacterOrganization(),
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }

        viewModel.removeFromAlbum(setOf("missing"))
        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.notice is CharacterDetailNotice.Stale)
    }

    @Test
    fun removalUsesTheCharacterRelationshipShownOnScreen() = runTest(dispatcher) {
        val repository = DetailAlbumsRepository().apply {
            albumsOverview.value = AlbumsOverview(
                characters = listOf(characterWithHead(7, "head-1")),
                unresolvedGroupCount = 0,
                duplicateGroupCount = 0,
            )
        }
        val organization = FakeCharacterOrganization()
        val viewModel = CharacterDetailViewModel(7, repository, organization)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
        advanceUntilIdle()

        viewModel.removeFromAlbum(setOf("head-1"))
        advanceUntilIdle()

        assertEquals(CharacterHeadState(7, null), organization.lastExpectedStates["head-1"])
    }
}

private class DetailAlbumsRepository : AlbumsRepository {
    override val albumsOverview = MutableStateFlow(AlbumsOverview.Empty)
    override val unresolvedGroups = MutableStateFlow<List<UnresolvedGroupSummary>>(emptyList())
    override val duplicateGroups = MutableStateFlow<List<DuplicateGroupSummary>>(emptyList())
}

private class FakeCharacterOrganization : CharacterOrganization {
    var renameResult: CharacterMutationResult = CharacterMutationResult.Changed()
    var renameGate: CompletableDeferred<Unit>? = null
    var renameCalls = 0
    var lastExpectedStates: Map<String, CharacterHeadState> = emptyMap()

    override suspend fun headStates(headIds: Set<String>): Map<String, CharacterHeadState> =
        emptyMap()

    override suspend fun hasUnresolvedHeads(): Boolean = false

    override suspend fun unresolvedGroupHeadIds(groupId: String): Set<String> = emptySet()

    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
    ): CharacterMutationResult {
        lastExpectedStates = expectedAssignments
        return CharacterMutationResult.Unchanged
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult = CharacterMutationResult.Unchanged

    override suspend fun renameCharacter(
        characterId: Long,
        name: String,
    ): CharacterMutationResult {
        renameCalls += 1
        renameGate?.await()
        return renameResult
    }

    override suspend fun deleteCharacter(characterId: Long): CharacterMutationResult =
        CharacterMutationResult.Unchanged

    override suspend fun mergeUnresolvedGroups(
        expectedMembershipByGroup: Map<String, Set<String>>,
    ): CharacterMutationResult = CharacterMutationResult.Unchanged

    override suspend fun splitUnresolvedGroup(
        groupId: String,
        selectedHeadIds: Set<String>,
        expectedHeadIds: Set<String>,
    ): CharacterMutationResult = CharacterMutationResult.Unchanged

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult = CharacterMutationResult.Unchanged

    override suspend fun rankCharacters(
        headIds: Set<String>,
        order: CharacterSortOrder,
    ): List<CharacterRanking> = emptyList()
}

private fun characterWithHead(characterId: Long, headId: String): CharacterAlbumSummary {
    val photo = PhotoAsset(
        id = "photo-$headId",
        contentUri = "content://photo-$headId",
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = null,
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1,
        dateAddedMillis = 1,
        dateModifiedMillis = 1,
    )
    val head = AlbumHeadSummary(
        id = headId,
        photo = photo,
        bounds = HeadBounds(0f, 0f, 1f, 1f),
    )
    return CharacterAlbumSummary(
        id = characterId,
        name = "캐릭터",
        photos = listOf(photo),
        representativePhoto = photo,
        representativeHeadBounds = head.bounds,
        heads = listOf(head),
    )
}
