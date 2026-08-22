package com.stratocanvas.animekit.feature.duplicates

import com.stratocanvas.animekit.core.analysis.DuplicateScanCoordinator
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.MediaDeletionFailureKind
import com.stratocanvas.animekit.core.domain.MediaDeletionOutcome
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class DuplicateImagesViewModelTest {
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
    fun refreshRequestsAnIndependentScan() = runTest(dispatcher) {
        val scan = FakeScanCoordinator()
        val viewModel = viewModel(scan = scan)
        collect(viewModel)
        advanceUntilIdle()

        assertEquals(1, scan.requestCount)
        viewModel.refresh()
        advanceUntilIdle()
        assertEquals(2, scan.requestCount)
    }

    @Test
    fun idleFailedAndReadyEmptyStatesAreDistinct() = runTest(dispatcher) {
        val scan = FakeScanCoordinator(DuplicateScanState.Idle)
        val viewModel = viewModel(
            groups = MutableStateFlow(emptyList()),
            scan = scan,
        )
        collect(viewModel)
        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.isInitialLoading)
        assertFalse(viewModel.uiState.value.showError)
        assertFalse(viewModel.uiState.value.showEmpty)

        scan.state.value = DuplicateScanState.Failed
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.isInitialLoading)
        assertTrue(viewModel.uiState.value.showError)
        assertFalse(viewModel.uiState.value.showEmpty)

        scan.state.value = DuplicateScanState.Ready
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.showEmpty)
        assertFalse(viewModel.uiState.value.showError)
    }

    @Test
    fun recommendedMergeRequiresIdentityAndOpensConfirmation() = runTest(dispatcher) {
        val groups = MutableStateFlow(
            listOf(duplicateGroup(canDeleteOriginals = false, identity = false)),
        )
        val viewModel = viewModel(groups = groups)
        collect(viewModel)
        advanceUntilIdle()

        viewModel.requestRecommendedMerge("group-1")
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.confirmation)

        groups.value = listOf(duplicateGroup(canDeleteOriginals = true, identity = true))
        advanceUntilIdle()
        viewModel.requestRecommendedMerge("group-1")
        advanceUntilIdle()
        assertEquals("photo-1", viewModel.uiState.value.confirmation?.keeperId)
    }

    @Test
    fun staleGroupAbortsDeletionAndRetriesScan() = runTest(dispatcher) {
        val groups = MutableStateFlow(listOf(duplicateGroup()))
        val scan = FakeScanCoordinator()
        val viewModel = viewModel(groups = groups, scan = scan)
        collect(viewModel)
        advanceUntilIdle()
        val initialRequests = scan.requestCount

        viewModel.requestRecommendedMerge("group-1")
        groups.value = listOf(duplicateGroup(id = "group-2"))
        advanceUntilIdle()
        viewModel.confirmDeletion()
        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.notice is DuplicateImagesNotice.StaleGroup)
        assertEquals(initialRequests + 1, scan.requestCount)
        assertNull(viewModel.uiState.value.activeDeletionRequest)
    }

    @Test
    fun approvedDeletionClearsOnlyItsMatchingRequest() = runTest(dispatcher) {
        val groups = MutableStateFlow(listOf(duplicateGroup()))
        val viewModel = viewModel(groups = groups)
        collect(viewModel)
        advanceUntilIdle()

        viewModel.requestRecommendedMerge("group-1")
        viewModel.confirmDeletion()
        advanceUntilIdle()
        val request = viewModel.uiState.value.activeDeletionRequest ?: error("missing request")
        groups.value = emptyList()
        advanceUntilIdle()
        assertTrue(
            viewModel.onDeletionOutcome(
                MediaDeletionOutcome.Approved(request.requestId, request.photoIds),
            ),
        )
        advanceUntilIdle()

        assertNull(viewModel.uiState.value.activeDeletionRequest)
    }

    @Test
    fun approvedDeletionReenablesMergeOnRemainingGroups() = runTest(dispatcher) {
        val remaining = duplicateGroup(id = "group-2")
        val groups = MutableStateFlow(listOf(duplicateGroup(), remaining))
        val scan = FakeScanCoordinator()
        val viewModel = viewModel(groups = groups, scan = scan)
        collect(viewModel)
        advanceUntilIdle()
        val scansAfterLoad = scan.requestCount

        viewModel.requestRecommendedMerge("group-1")
        viewModel.confirmDeletion()
        advanceUntilIdle()
        val request = viewModel.uiState.value.activeDeletionRequest ?: error("missing request")
        groups.value = listOf(remaining)
        advanceUntilIdle()
        assertTrue(
            viewModel.onDeletionOutcome(
                MediaDeletionOutcome.Approved(request.requestId, request.photoIds),
            ),
        )
        advanceUntilIdle()

        assertNull(viewModel.uiState.value.activeDeletionRequest)
        assertNull(viewModel.uiState.value.confirmation)
        assertEquals(scansAfterLoad + 1, scan.requestCount)
        viewModel.requestRecommendedMerge("group-2")
        advanceUntilIdle()
        assertEquals("group-2", viewModel.uiState.value.confirmation?.groupId)
        assertEquals("photo-1", viewModel.uiState.value.confirmation?.keeperId)
    }

    @Test
    fun dismissConfirmationIgnoresADifferentGroup() = runTest(dispatcher) {
        val viewModel = viewModel()
        collect(viewModel)
        advanceUntilIdle()

        viewModel.requestRecommendedMerge("group-1")
        advanceUntilIdle()
        viewModel.dismissConfirmation("group-2")
        advanceUntilIdle()
        assertEquals("group-1", viewModel.uiState.value.confirmation?.groupId)

        viewModel.dismissConfirmation("group-1")
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.confirmation)
    }

    @Test
    fun unrelatedDeletionOutcomeIsNotConsumed() = runTest(dispatcher) {
        val viewModel = viewModel()
        collect(viewModel)
        advanceUntilIdle()
        viewModel.requestRecommendedMerge("group-1")
        viewModel.confirmDeletion()
        advanceUntilIdle()
        val request = viewModel.uiState.value.activeDeletionRequest ?: error("missing request")

        assertFalse(
            viewModel.onDeletionOutcome(
                MediaDeletionOutcome.Cancelled("another-request"),
            ),
        )
        assertEquals(request, viewModel.uiState.value.activeDeletionRequest)
    }

    @Test
    fun failedDeletionSurfacesANotice() = runTest(dispatcher) {
        val viewModel = viewModel()
        collect(viewModel)
        advanceUntilIdle()
        viewModel.requestRecommendedMerge("group-1")
        viewModel.confirmDeletion()
        advanceUntilIdle()
        val request = viewModel.uiState.value.activeDeletionRequest ?: error("missing request")

        assertTrue(
            viewModel.onDeletionOutcome(
                MediaDeletionOutcome.Failed(
                    requestId = request.requestId,
                    confirmedIds = emptyList(),
                    failedIds = request.photoIds,
                    reason = MediaDeletionFailureKind.LauncherException,
                ),
            ),
        )
        advanceUntilIdle()

        assertTrue(viewModel.uiState.value.notice is DuplicateImagesNotice.DeletionFailed)
    }

    @Test
    fun openPhotoEmitsSortedAnchors() = runTest(dispatcher) {
        val viewModel = viewModel()
        val effects = mutableListOf<DuplicateImagesEffect>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.effects.collect { effect -> effects += effect }
        }
        collect(viewModel)
        advanceUntilIdle()

        viewModel.openPhoto("group-1", "photo-2")
        advanceUntilIdle()

        assertEquals(
            DuplicateImagesEffect.OpenComparison(
                groupId = "group-1",
                anchorPhotoIds = listOf("photo-1", "photo-2"),
                initialPhotoId = "photo-2",
            ),
            effects.single(),
        )
    }

    private fun TestScope.collect(viewModel: DuplicateImagesViewModel) {
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            viewModel.uiState.collect()
        }
    }

    private fun viewModel(
        groups: MutableStateFlow<List<DuplicateGroupSummary>> =
            MutableStateFlow(listOf(duplicateGroup())),
        scan: FakeScanCoordinator = FakeScanCoordinator(),
    ) = DuplicateImagesViewModel(
        albumsRepository = FakeAlbumsRepository(groups),
        scanCoordinator = scan,
    )
}

private class FakeAlbumsRepository(
    override val duplicateGroups: Flow<List<DuplicateGroupSummary>>,
) : AlbumsRepository {
    override val albumsOverview = MutableStateFlow(AlbumsOverview.Empty)
    override val unresolvedGroups = MutableStateFlow<List<UnresolvedGroupSummary>>(emptyList())
}

private class FakeScanCoordinator(
    initial: DuplicateScanState = DuplicateScanState.Ready,
) : DuplicateScanCoordinator {
    override val state = MutableStateFlow(initial)
    var requestCount = 0

    override suspend fun requestScan() {
        requestCount += 1
    }
}

private fun duplicateGroup(
    id: String = "group-1",
    canDeleteOriginals: Boolean = true,
    identity: Boolean = true,
) = DuplicateGroupSummary(
    id = id,
    orderedPhotos = listOf(
        photo("photo-1", identity),
        photo("photo-2", identity),
    ),
    recommendedKeeper = photo("photo-1", identity),
    minimumSimilarity = 1f,
    canDeleteOriginals = canDeleteOriginals,
)

private fun photo(id: String, identity: Boolean) = PhotoAsset(
    id = id,
    contentUri = "content://$id",
    origin = PhotoOrigin.MediaStore,
    mediaStoreVolume = "external".takeIf { identity },
    mediaStoreId = 1L.takeIf { identity },
    displayName = "$id.jpg",
    mimeType = "image/jpeg",
    width = 100,
    height = 100,
    sizeBytes = 1,
    dateAddedMillis = 1,
    dateModifiedMillis = 1,
)
