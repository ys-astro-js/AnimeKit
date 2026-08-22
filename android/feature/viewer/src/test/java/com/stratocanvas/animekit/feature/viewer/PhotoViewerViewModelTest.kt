package com.stratocanvas.animekit.feature.viewer

import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AnalysisStatus
import com.stratocanvas.animekit.core.domain.CharacterHeadState
import com.stratocanvas.animekit.core.domain.CharacterMutationResult
import com.stratocanvas.animekit.core.domain.CharacterOrganization
import com.stratocanvas.animekit.core.domain.CharacterRanking
import com.stratocanvas.animekit.core.domain.CharacterSortOrder
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.MediaDeletionFailureKind
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoViewerAnnotationHead
import com.stratocanvas.animekit.core.domain.PhotoViewerItem
import com.stratocanvas.animekit.core.domain.PhotoViewerMode
import com.stratocanvas.animekit.core.domain.PhotoViewerRemoveAction
import com.stratocanvas.animekit.core.domain.PhotoViewerRepository
import com.stratocanvas.animekit.core.domain.PhotoViewerSnapshot
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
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
class PhotoViewerViewModelTest {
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
    fun albumRemovalUsesOnlyTheCurrentCharactersHeads() = runTest(dispatcher) {
        val organization = FakeOrganization()
        val viewModel = viewModel(
            snapshot = characterSnapshot(
                actionHeadIds = listOf("head-current"),
                annotationHeads = listOf(
                    annotation("head-current", characterId = 7, highlighted = true),
                    annotation("head-other", characterId = 8, highlighted = false),
                ),
            ),
            organization = organization,
        )
        collect(viewModel)
        advanceUntilIdle()

        viewModel.remove("photo-1")
        advanceUntilIdle()

        assertEquals(setOf("head-current"), organization.lastAssignHeadIds)
        assertEquals(null, organization.lastAssignTarget)
    }

    @Test
    fun reviewRemovalUsesOnlyTheCurrentHead() = runTest(dispatcher) {
        val organization = FakeOrganization().apply {
            states = mapOf("head-1" to CharacterHeadState(null, "group-1"))
        }
        val viewModel = viewModel(
            source = PhotoViewerSourceKey.Unresolved("group-1", listOf("head-1")),
            snapshot = unresolvedSnapshot(actionHeadIds = listOf("head-1")),
            organization = organization,
        )
        collect(viewModel)
        advanceUntilIdle()

        viewModel.remove("head-1")
        advanceUntilIdle()

        assertEquals(setOf("head-1"), organization.lastRemovedHeadIds)
    }

    @Test
    fun changeCharacterOpensAssignmentForActionHeadsOnly() = runTest(dispatcher) {
        val viewModel = viewModel(
            snapshot = characterSnapshot(actionHeadIds = listOf("head-current", "head-same-photo")),
        )
        val effects = mutableListOf<PhotoViewerEffect>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.effects.collect { effect -> effects += effect }
        }
        collect(viewModel)
        advanceUntilIdle()

        viewModel.changeCharacter("photo-1")
        advanceUntilIdle()

        assertEquals(
            listOf("head-current", "head-same-photo"),
            (effects.single() as PhotoViewerEffect.OpenAssignment).headIds,
        )
    }

    @Test
    fun reanalysisFailureLeavesExistingDataAndShowsNotice() = runTest(dispatcher) {
        val analysis = FakeAnalysis().apply {
            reanalysisResult = ReanalysisRequestResult.PhotoUnavailable
        }
        val viewModel = viewModel(analysis = analysis)
        collect(viewModel)
        advanceUntilIdle()

        viewModel.reanalyze("photo-1")
        advanceUntilIdle()

        val notice = viewModel.uiState.value.notice
        assertTrue(notice is PhotoViewerNotice.Failed)
        notice as PhotoViewerNotice.Failed
        assertEquals(PhotoViewerFailureKind.SourceAccess, notice.kind)
        assertEquals(1, analysis.reanalysisCalls)
        assertTrue(analysis.reanalyzedPhotoIds.isEmpty())
    }

    @Test
    fun activeAnalysisDisablesReanalysis() = runTest(dispatcher) {
        val analysis = FakeAnalysis()
        val viewModel = viewModel(
            snapshot = characterSnapshot().copy(analysisIsActive = true),
            analysis = analysis,
        )
        collect(viewModel)
        advanceUntilIdle()

        viewModel.reanalyze("photo-1")
        advanceUntilIdle()

        assertEquals(0, analysis.reanalysisCalls)
    }

    @Test
    fun successfulReanalysisClosesTheViewer() = runTest(dispatcher) {
        val analysis = FakeAnalysis()
        val viewModel = viewModel(analysis = analysis)
        val effects = mutableListOf<PhotoViewerEffect>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.effects.collect { effect -> effects += effect }
        }
        collect(viewModel)
        advanceUntilIdle()

        viewModel.reanalyze("photo-1")
        advanceUntilIdle()

        assertEquals(listOf("photo-1"), analysis.reanalyzedPhotoIds)
        assertEquals(PhotoViewerEffect.Close, effects.single())
    }

    @Test
    fun deleteOriginalRequestsSystemDeletionForMediaStorePhotos() = runTest(dispatcher) {
        val viewModel = viewModel()
        val effects = mutableListOf<PhotoViewerEffect>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.effects.collect { effect -> effects += effect }
        }
        collect(viewModel)
        advanceUntilIdle()

        viewModel.deleteOriginal("photo-1")
        advanceUntilIdle()

        val deletion = effects.single() as PhotoViewerEffect.RequestOriginalDeletion
        assertEquals(listOf("photo-1"), deletion.request.photoIds)
        assertTrue(deletion.request.requestId.isNotBlank())
    }

    @Test
    fun keepCurrentDeletesTheOtherDuplicatePhotos() = runTest(dispatcher) {
        val viewModel = viewModel(
            source = PhotoViewerSourceKey.Duplicate("group-1", listOf("photo-1", "photo-2")),
            snapshot = duplicateSnapshot(),
        )
        val effects = mutableListOf<PhotoViewerEffect>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.effects.collect { effect -> effects += effect }
        }
        collect(viewModel)
        advanceUntilIdle()

        viewModel.keepCurrent("photo-2")
        advanceUntilIdle()

        val deletion = effects.single() as PhotoViewerEffect.RequestOriginalDeletion
        assertEquals(listOf("photo-1"), deletion.request.photoIds)
        assertTrue(viewModel.uiState.value.isBusy)

        assertFalse(
            viewModel.onDeletionOutcome(MediaDeletionOutcome.Cancelled("another-request")),
        )
        assertTrue(viewModel.uiState.value.isBusy)

        assertTrue(
            viewModel.onDeletionOutcome(
                MediaDeletionOutcome.Failed(
                    requestId = deletion.request.requestId,
                    confirmedIds = emptyList(),
                    failedIds = deletion.request.photoIds,
                    reason = MediaDeletionFailureKind.LauncherException,
                ),
            ),
        )
        advanceUntilIdle()

        assertFalse(viewModel.uiState.value.isBusy)
        val notice = viewModel.uiState.value.notice as PhotoViewerNotice.Failed
        assertEquals(PhotoViewerFailureKind.Deletion, notice.kind)
    }

    private fun TestScope.collect(viewModel: PhotoViewerViewModel) {
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
    }

    private fun viewModel(
        source: PhotoViewerSourceKey = PhotoViewerSourceKey.Character(7),
        snapshot: PhotoViewerSnapshot = characterSnapshot(),
        organization: FakeOrganization = FakeOrganization(),
        analysis: FakeAnalysis = FakeAnalysis(),
    ) = PhotoViewerViewModel(
        source = source,
        repository = FakeViewerRepository(snapshot),
        organizationService = organization,
        analysisCoordinator = analysis,
    )
}

private class FakeViewerRepository(
    snapshot: PhotoViewerSnapshot,
) : PhotoViewerRepository {
    private val snapshots = MutableStateFlow(snapshot)
    override fun observe(source: PhotoViewerSourceKey): Flow<PhotoViewerSnapshot> = snapshots
}

private class FakeOrganization : CharacterOrganization {
    var states: Map<String, CharacterHeadState> = emptyMap()
    var lastAssignHeadIds: Set<String> = emptySet()
    var lastAssignTarget: Long? = Long.MIN_VALUE
    var lastRemovedHeadIds: Set<String> = emptySet()

    override suspend fun headStates(headIds: Set<String>): Map<String, CharacterHeadState> =
        states.filterKeys(headIds::contains)

    override suspend fun hasUnresolvedHeads(): Boolean = false
    override suspend fun unresolvedGroupHeadIds(groupId: String): Set<String> = emptySet()
    override suspend fun assignHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
        targetCharacterId: Long?,
    ): CharacterMutationResult {
        lastAssignHeadIds = expectedAssignments.keys
        lastAssignTarget = targetCharacterId
        return CharacterMutationResult.Changed(expectedAssignments.keys, targetCharacterId)
    }

    override suspend fun createCharacter(
        name: String,
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult = CharacterMutationResult.Unchanged

    override suspend fun renameCharacter(characterId: Long, name: String) =
        CharacterMutationResult.Unchanged

    override suspend fun deleteCharacter(characterId: Long) = CharacterMutationResult.Unchanged
    override suspend fun mergeUnresolvedGroups(expectedMembershipByGroup: Map<String, Set<String>>) =
        CharacterMutationResult.Unchanged

    override suspend fun splitUnresolvedGroup(
        groupId: String,
        selectedHeadIds: Set<String>,
        expectedHeadIds: Set<String>,
    ) = CharacterMutationResult.Unchanged

    override suspend fun removeUnresolvedHeads(
        expectedAssignments: Map<String, CharacterHeadState>,
    ): CharacterMutationResult {
        lastRemovedHeadIds = expectedAssignments.keys
        return CharacterMutationResult.Changed(expectedAssignments.keys)
    }

    override suspend fun rankCharacters(
        headIds: Set<String>,
        order: CharacterSortOrder,
    ): List<CharacterRanking> = emptyList()
}

private class FakeAnalysis : AnalysisCoordinator {
    override val status: Flow<AnalysisStatus> = MutableStateFlow(AnalysisStatus.Idle)
    var reanalysisResult: ReanalysisRequestResult = ReanalysisRequestResult.Enqueued(
        AnalysisRun(
            id = "run",
            revision = "rev",
            state = AnalysisRunState.Queued,
            createdAtMillis = 1,
            startedAtMillis = null,
            finishedAtMillis = null,
            totalPhotos = 1,
            succeededPhotos = 0,
            failedPhotos = 0,
            currentPhotoId = null,
            lastFailureKind = null,
            lastError = null,
            affectedCharacterIds = emptySet(),
        ),
    )
    var reanalyzedPhotoIds = emptyList<String>()
    var reanalysisCalls = 0

    override suspend fun requestAnalysis() = Unit
    override suspend fun requestReanalysis(photoId: String): ReanalysisRequestResult {
        reanalysisCalls += 1
        if (reanalysisResult is ReanalysisRequestResult.Enqueued) {
            reanalyzedPhotoIds = reanalyzedPhotoIds + photoId
        }
        return reanalysisResult
    }
    override suspend fun cancel() = Unit
    override fun registerDailyAnalysis() = Unit
}

private fun characterSnapshot(
    actionHeadIds: List<String> = listOf("head-current"),
    annotationHeads: List<PhotoViewerAnnotationHead> = listOf(
        annotation("head-current", characterId = 7, highlighted = true),
    ),
) = PhotoViewerSnapshot(
    source = PhotoViewerSourceKey.Character(7),
    title = "아냐",
    items = listOf(
        PhotoViewerItem(
            id = "photo-1",
            photo = photo("photo-1"),
            title = "아냐",
            actionHeadIds = actionHeadIds,
            annotationHeads = annotationHeads,
            highlightedCharacterId = 7,
            canDeleteOriginal = true,
            removeAction = PhotoViewerRemoveAction.RemoveFromAlbum,
        ),
    ),
    registeredCharacterCount = 2,
    analysisIsActive = false,
)

private fun unresolvedSnapshot(actionHeadIds: List<String>) = PhotoViewerSnapshot(
    source = PhotoViewerSourceKey.Unresolved("group-1", listOf("head-1")),
    title = "검토 필요",
    items = listOf(
        PhotoViewerItem(
            id = "head-1",
            photo = photo("photo-1"),
            title = "검토 필요",
            actionHeadIds = actionHeadIds,
            annotationHeads = listOf(annotation("head-1", characterId = null, highlighted = true)),
            highlightedCharacterId = null,
            canDeleteOriginal = false,
            removeAction = PhotoViewerRemoveAction.RemoveFromReview,
        ),
    ),
    registeredCharacterCount = 1,
    analysisIsActive = false,
)

private fun duplicateSnapshot() = PhotoViewerSnapshot(
    source = PhotoViewerSourceKey.Duplicate("group-1", listOf("photo-1", "photo-2")),
    title = "중복됨",
    items = listOf(
        PhotoViewerItem(
            id = "photo-1",
            photo = photo("photo-1"),
            title = "100 × 100",
            subtitle = "JPG",
            actionHeadIds = emptyList(),
            annotationHeads = emptyList(),
            highlightedCharacterId = null,
            canDeleteOriginal = false,
            canKeepAsDuplicateKeeper = true,
            removeAction = null,
        ),
        PhotoViewerItem(
            id = "photo-2",
            photo = photo("photo-2"),
            title = "100 × 100",
            subtitle = "JPG",
            actionHeadIds = emptyList(),
            annotationHeads = emptyList(),
            highlightedCharacterId = null,
            canDeleteOriginal = false,
            canKeepAsDuplicateKeeper = true,
            removeAction = null,
        ),
    ),
    registeredCharacterCount = 0,
    analysisIsActive = false,
    mode = PhotoViewerMode.DuplicateComparison,
)

private fun annotation(
    id: String,
    characterId: Long?,
    highlighted: Boolean,
) = PhotoViewerAnnotationHead(
    id = id,
    bounds = HeadBounds(0f, 0f, 1f, 1f),
    characterId = characterId,
    characterName = characterId?.toString(),
    isHighlighted = highlighted,
)

private fun photo(id: String) = PhotoAsset(
    id = id,
    contentUri = "content://$id",
    origin = PhotoOrigin.MediaStore,
    mediaStoreVolume = "external",
    mediaStoreId = 1,
    displayName = null,
    mimeType = "image/jpeg",
    width = 100,
    height = 100,
    sizeBytes = 1,
    dateAddedMillis = 1,
    dateModifiedMillis = 1,
)
