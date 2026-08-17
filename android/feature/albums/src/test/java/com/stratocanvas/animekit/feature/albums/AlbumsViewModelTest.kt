package com.stratocanvas.animekit.feature.albums

import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.domain.AlbumHeadSummary
import com.stratocanvas.animekit.core.domain.AlbumsOverview
import com.stratocanvas.animekit.core.domain.AlbumsRepository
import com.stratocanvas.animekit.core.domain.AnalysisRun
import com.stratocanvas.animekit.core.domain.AnalysisRunState
import com.stratocanvas.animekit.core.domain.AnalysisStatus
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.CharacterAlbumSummary
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.DuplicateGroupSummary
import com.stratocanvas.animekit.core.domain.HeadBounds
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAccessRequestState
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.ReanalysisRequestResult
import com.stratocanvas.animekit.core.domain.SyncCursor
import com.stratocanvas.animekit.core.domain.UnresolvedGroupSummary
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import java.io.ByteArrayInputStream
import java.io.IOException
import java.io.InputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AlbumsViewModelTest {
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
    fun combinesLoadingPermissionAndEveryAnalysisState() = runTest(dispatcher) {
        val fixture = fixture()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        assertEquals(MediaLibraryStatus.InitialSyncing, fixture.viewModel.uiState.value.mediaStatus)
        fixture.mediaCoordinator.refresh()
        advanceUntilIdle()
        assertEquals(MediaLibraryStatus.Ready, fixture.viewModel.uiState.value.mediaStatus)

        PhotoLibraryAccess.entries.forEach { access ->
            fixture.mediaSource.access = access
            fixture.viewModel.onPermissionResult()
            advanceUntilIdle()
            assertEquals(access, fixture.viewModel.uiState.value.permission)
        }

        AnalysisRunState.entries.forEach { state ->
            fixture.analysis.updateStatus(AnalysisStatus.Current(run("run-1", state)))
            advanceUntilIdle()
            assertEquals(state, fixture.viewModel.uiState.value.analysisRun?.state)
            assertTrue(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)
        }

        fixture.viewModel.onDismissAnalysisToolbar()
        advanceUntilIdle()
        assertFalse(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)

        fixture.analysis.updateStatus(AnalysisStatus.Current(run("run-2", AnalysisRunState.Queued)))
        advanceUntilIdle()
        assertTrue(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)
    }

    @Test
    fun pickerPartialFailureKeepsSuccessfulPhotosAndExposesMessage() = runTest(dispatcher) {
        val fixture = fixture()
        fixture.mediaSource.failedUris += "content://picker/bad"
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.viewModel.onPickerResult(
            listOf("content://picker/good", "content://picker/bad"),
        )
        advanceUntilIdle()

        assertEquals(
            listOf("content://picker/good"),
            fixture.photoRepository.snapshot().photos.map(PhotoAsset::contentUri),
        )
        assertEquals(AlbumsMessage.PickerImportFailed(1), fixture.viewModel.uiState.value.message)

        fixture.viewModel.onMessageShown()
        advanceUntilIdle()
        assertEquals(null, fixture.viewModel.uiState.value.message)
    }

    @Test
    fun pickerGrantFailureIsNotCountedAsAnImportAndIsExposed() = runTest(dispatcher) {
        val fixture = fixture()
        fixture.mediaSource.grantFailures += "content://picker/no-grant"
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.viewModel.onPickerResult(listOf("content://picker/no-grant"))
        advanceUntilIdle()

        assertEquals(
            PhotoAvailability.PersistGrantFailed,
            fixture.photoRepository.snapshot().photos.single().availability,
        )
        assertEquals(
            AlbumsMessage.PickerImportFailedCompletely,
            fixture.viewModel.uiState.value.message,
        )
    }

    @Test
    fun permanentlyDeniedPermissionOpensSettingsInsteadOfRequestingAgain() = runTest(dispatcher) {
        val fixture = fixture()

        val requestEffect = async(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.effects.first()
        }
        fixture.viewModel.onPhotoAccessClicked(PhotoAccessRequestState.DeniedCanAskAgain)
        assertEquals(
            AlbumsEffect.RequestPhotoAccess(listOf("photo-permission")),
            requestEffect.await(),
        )

        val settingsEffect = async(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.effects.first()
        }
        fixture.viewModel.onPhotoAccessClicked(PhotoAccessRequestState.DeniedPermanently)
        assertEquals(AlbumsEffect.OpenAppSettings, settingsEffect.await())
    }

    @Test
    fun emptyTerminalRunIsNotRestoredAsAVisibleToolbar() = runTest(dispatcher) {
        val fixture = fixture()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.analysis.updateStatus(
            AnalysisStatus.Current(
                run("empty-completed", AnalysisRunState.Completed, totalPhotos = 0),
            ),
        )
        advanceUntilIdle()

        assertFalse(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)

        fixture.analysis.updateStatus(
            AnalysisStatus.Current(
                run("active-empty", AnalysisRunState.Running, totalPhotos = 0),
            ),
        )
        advanceUntilIdle()
        assertTrue(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)
    }

    @Test
    fun persistedTerminalRunStaysHiddenButSessionRunRemainsVisibleAfterCompletion() =
        runTest(dispatcher) {
            val status = MutableStateFlow<AnalysisStatus>(
                AnalysisStatus.Current(run("persisted", AnalysisRunState.Completed)),
            )
            val fixture = fixture(analysisStatus = status)
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                fixture.viewModel.uiState.collect()
            }
            advanceUntilIdle()

            assertFalse(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)

            status.value = AnalysisStatus.Current(run("session", AnalysisRunState.Running))
            advanceUntilIdle()
            assertTrue(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)

            status.value = AnalysisStatus.Current(run("session", AnalysisRunState.Completed))
            advanceUntilIdle()
            assertTrue(fixture.viewModel.uiState.value.isAnalysisToolbarVisible)
        }

    @Test
    fun cancelAnalysisDelegatesAndExposesFailure() = runTest(dispatcher) {
        val fixture = fixture()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.viewModel.onCancelAnalysis()
        advanceUntilIdle()
        assertEquals(1, fixture.analysis.cancelCount)

        fixture.analysis.cancelFailure = IOException("cancel failed")
        fixture.viewModel.onCancelAnalysis()
        advanceUntilIdle()
        assertEquals(AlbumsMessage.AnalysisCancellationFailed, fixture.viewModel.uiState.value.message)
    }

    @Test
    fun characterMutationCompletionRunsOnlyAfterSuccess() = runTest(dispatcher) {
        val mutations = FakeCharacterMutations()
        val fixture = fixture(characterMutations = mutations)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }
        var assignmentCompletions = 0
        var creationCompletions = 0

        fixture.viewModel.onAssignUnresolvedGroup("group", 7) { assignmentCompletions += 1 }
        fixture.viewModel.onCreateCharacter("group", "Hero") { creationCompletions += 1 }
        advanceUntilIdle()

        assertEquals(1, assignmentCompletions)
        assertEquals(1, creationCompletions)

        mutations.assignmentFailure = IOException("assignment failed")
        mutations.creationFailure = IOException("creation failed")
        fixture.viewModel.onAssignUnresolvedGroup("group", 7) { assignmentCompletions += 1 }
        fixture.viewModel.onCreateCharacter("group", "Hero") { creationCompletions += 1 }
        advanceUntilIdle()

        assertEquals(1, assignmentCompletions)
        assertEquals(1, creationCompletions)
        assertEquals(AlbumsMessage.CharacterCreationFailed, fixture.viewModel.uiState.value.message)
    }

    @Test
    fun currentAnalysisPhotoIsResolvedFromTheLibrary() = runTest(dispatcher) {
        val fixture = fixture()
        val currentPhoto = photo("current")
        fixture.photoRepository.upsertPhotos(listOf(currentPhoto))
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.analysis.updateStatus(
            AnalysisStatus.Current(run("running", AnalysisRunState.Running, currentPhoto.id)),
        )
        advanceUntilIdle()

        assertEquals(currentPhoto, fixture.viewModel.uiState.value.currentPhoto)
    }

    @Test
    fun analysisReviewContainsOnlyHeadsProcessedByThatRun() = runTest(dispatcher) {
        val currentPhoto = photo("current").copy(analysisRunId = "run-1")
        val historicalPhoto = photo("historical").copy(analysisRunId = "run-0")
        val currentHead = AlbumHeadSummary(
            id = "current-head",
            photo = currentPhoto,
            bounds = HeadBounds(0f, 0f, 1f, 1f),
        )
        val historicalHead = AlbumHeadSummary(
            id = "historical-head",
            photo = historicalPhoto,
            bounds = HeadBounds(0f, 0f, 1f, 1f),
        )
        val overview = AlbumsOverview(
            characters = listOf(
                CharacterAlbumSummary(
                    id = 7,
                    name = "Hero",
                    photos = listOf(currentPhoto, historicalPhoto),
                    representativePhoto = historicalPhoto,
                    representativeHeadBounds = historicalHead.bounds,
                    heads = listOf(historicalHead, currentHead),
                ),
            ),
            unresolvedGroupCount = 1,
            duplicateGroupCount = 0,
        )
        val unresolved = UnresolvedGroupSummary(
            id = "group",
            representative = historicalHead,
            members = listOf(historicalHead, currentHead),
        )
        val fixture = fixture(
            albumsOverview = MutableStateFlow(overview),
            unresolvedGroups = MutableStateFlow(listOf(unresolved)),
            analysisStatus = MutableStateFlow(
                AnalysisStatus.Current(run("run-1", AnalysisRunState.Completed)),
            ),
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        advanceUntilIdle()

        assertEquals(
            listOf("current-head"),
            fixture.viewModel.uiState.value.analysisUnresolvedGroups.single().members.map { it.id },
        )
        assertEquals(
            listOf("current-head"),
            fixture.viewModel.uiState.value.analysisCharacters.single().heads.map { it.id },
        )
    }

    @Test
    fun initialFailureIsExposedAndRetryReachesReady() = runTest(dispatcher) {
        val fixture = fixture()
        fixture.mediaSource.access = PhotoLibraryAccess.Full
        fixture.mediaSource.queryFailure = IOException("temporary")
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.mediaCoordinator.start(backgroundScope)
        advanceUntilIdle()
        assertTrue(fixture.viewModel.uiState.value.mediaStatus is MediaLibraryStatus.Failed)

        fixture.mediaSource.queryFailure = null
        fixture.viewModel.onRetryMediaSync()
        runCurrent()

        assertEquals(MediaLibraryStatus.Ready, fixture.viewModel.uiState.value.mediaStatus)
    }

    @Test
    fun resumeRefreshesOnlyWhenPhotoAccessChanged() = runTest(dispatcher) {
        val fixture = fixture()
        val coordinatorScope = CoroutineScope(
            SupervisorJob() + UnconfinedTestDispatcher(testScheduler),
        )
        try {
            fixture.mediaCoordinator.start(coordinatorScope)
            advanceUntilIdle()
            val initialQueryCount = fixture.mediaSource.queryCount

            fixture.viewModel.onResume()
            advanceUntilIdle()

            assertEquals(initialQueryCount, fixture.mediaSource.queryCount)

            fixture.mediaSource.access = PhotoLibraryAccess.Full
            fixture.viewModel.onResume()
            advanceUntilIdle()

            assertTrue(fixture.mediaSource.queryCount > initialQueryCount)
        } finally {
            coordinatorScope.cancel()
        }
    }

    @Test
    fun readinessIsNotBlockedByDelayedOverviewOrAnalysisObservers() = runTest(dispatcher) {
        val fixture = fixture(
            albumsOverview = emptyFlow(),
            analysisStatus = emptyFlow(),
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            fixture.viewModel.uiState.collect()
        }

        fixture.mediaCoordinator.refresh()
        advanceUntilIdle()

        assertEquals(MediaLibraryStatus.Ready, fixture.viewModel.uiState.value.mediaStatus)
        assertEquals(AlbumsOverview.Empty, fixture.viewModel.uiState.value.overview)
        assertEquals(null, fixture.viewModel.uiState.value.analysisRun)
    }

    private fun fixture(
        albumsOverview: Flow<AlbumsOverview> = MutableStateFlow(AlbumsOverview.Empty),
        unresolvedGroups: Flow<List<UnresolvedGroupSummary>> = emptyFlow(),
        analysisStatus: Flow<AnalysisStatus>? = null,
        characterMutations: CharacterMutations? = null,
    ): Fixture {
        val albumsRepository = FakeAlbumsRepository(albumsOverview, unresolvedGroups)
        val photoRepository = FakePhotoRepository()
        val mediaSource = FakeMediaSourceRepository()
        val mediaCoordinator = MediaLibraryCoordinator(
            repository = photoRepository,
            mediaSource = mediaSource,
            clock = Clock.fixed(Instant.ofEpochMilli(10_000), ZoneOffset.UTC),
            ioDispatcher = dispatcher,
            onRefreshFailure = {},
        )
        val analysis = FakeAnalysisCoordinator(analysisStatus)
        return Fixture(
            viewModel = AlbumsViewModel(
                albumsRepository = albumsRepository,
                photoRepository = photoRepository,
                mediaSourceRepository = mediaSource,
                mediaLibraryCoordinator = mediaCoordinator,
                analysisCoordinator = analysis,
                characterMutations = characterMutations,
            ),
            photoRepository = photoRepository,
            mediaSource = mediaSource,
            mediaCoordinator = mediaCoordinator,
            analysis = analysis,
        )
    }

    private fun run(
        id: String,
        state: AnalysisRunState,
        currentPhotoId: String? = null,
        totalPhotos: Int = 4,
    ) = AnalysisRun(
        id = id,
        revision = "revision",
        state = state,
        createdAtMillis = 1,
        startedAtMillis = 2,
        finishedAtMillis = null,
        totalPhotos = totalPhotos,
        succeededPhotos = if (totalPhotos == 0) 0 else 2,
        failedPhotos = if (totalPhotos == 0) 0 else 1,
        currentPhotoId = currentPhotoId,
        lastFailureKind = null,
        lastError = null,
        affectedCharacterIds = emptySet(),
    )

    private fun photo(id: String) = PhotoAsset(
        id = id,
        contentUri = "content://media/$id",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = id.hashCode().toLong(),
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = 10_000,
        dateModifiedMillis = 10_000,
    )

    private data class Fixture(
        val viewModel: AlbumsViewModel,
        val photoRepository: FakePhotoRepository,
        val mediaSource: FakeMediaSourceRepository,
        val mediaCoordinator: MediaLibraryCoordinator,
        val analysis: FakeAnalysisCoordinator,
    )
}

private class FakeAlbumsRepository(
    override val albumsOverview: Flow<AlbumsOverview>,
    override val unresolvedGroups: Flow<List<UnresolvedGroupSummary>> = emptyFlow(),
) : AlbumsRepository {
    override val duplicateGroups: Flow<List<DuplicateGroupSummary>> = emptyFlow()
}

private class FakePhotoRepository : AnimeKitRepository {
    private val photoState = MutableStateFlow<List<PhotoAsset>>(emptyList())
    private var cursor: SyncCursor? = null
    override val photos: Flow<List<PhotoAsset>> = photoState

    override suspend fun snapshot() = LibrarySnapshot(photoState.value, cursor)

    override suspend fun findByMediaStoreIdentity(volume: String, mediaStoreId: Long) =
        photoState.value.firstOrNull {
            it.mediaStoreVolume == volume && it.mediaStoreId == mediaStoreId
        }

    override suspend fun findByContentUri(contentUri: String) =
        photoState.value.firstOrNull { it.contentUri == contentUri }

    override suspend fun initializeSyncCursor(cursor: SyncCursor): Boolean {
        if (this.cursor != null) return false
        this.cursor = cursor
        return true
    }

    override suspend fun upsertPhotos(photos: List<PhotoAsset>) {
        val byId = photoState.value.associateByTo(linkedMapOf(), PhotoAsset::id)
        photos.forEach { photo -> byId[photo.id] = photo }
        photoState.value = byId.values.toList()
    }

    override suspend fun upsertPhotosAndAdvanceCursor(
        photos: List<PhotoAsset>,
        cursor: SyncCursor,
    ) {
        upsertPhotos(photos)
        this.cursor = cursor
    }

    override suspend fun replacePhotoAnalysis(
        photoId: String,
        processingState: PhotoProcessingState,
        heads: List<DetectedHead>,
    ) = Unit

    override suspend fun updateAvailability(updates: Map<String, PhotoAvailability>) {
        photoState.value = photoState.value.map { photo ->
            updates[photo.id]?.let { availability -> photo.copy(availability = availability) }
                ?: photo
        }
    }
}

private class FakeMediaSourceRepository : MediaSourceRepository {
    var access: PhotoLibraryAccess = PhotoLibraryAccess.Denied
    var queryFailure: Throwable? = null
    var queryCount = 0
    val failedUris = mutableSetOf<String>()
    val grantFailures = mutableSetOf<String>()
    override val changes: Flow<Unit> = emptyFlow()

    override fun currentAccess() = access

    override fun permissionsForFullAccessRequest() = listOf("photo-permission")

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> {
        queryCount += 1
        return queryFailure?.let { throw it } ?: emptyList()
    }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset {
        if (contentUri in failedUris) error("unavailable")
        return PhotoAsset(
            id = contentUri,
            contentUri = contentUri,
            origin = PhotoOrigin.PhotoPicker,
            mediaStoreVolume = null,
            mediaStoreId = null,
            displayName = null,
            mimeType = "image/jpeg",
            width = 100,
            height = 100,
            sizeBytes = 1_000,
            dateAddedMillis = 10_000,
            dateModifiedMillis = null,
        )
    }

    override fun persistPickerUriPermission(contentUri: String) = contentUri !in grantFailures

    override fun openOriginal(contentUri: String): InputStream =
        ByteArrayInputStream(contentUri.toByteArray())
}

private class FakeAnalysisCoordinator(status: Flow<AnalysisStatus>? = null) : AnalysisCoordinator {
    private val mutableStatus = MutableStateFlow<AnalysisStatus>(AnalysisStatus.Idle)
    override val status = status ?: mutableStatus

    fun updateStatus(status: AnalysisStatus) {
        mutableStatus.value = status
    }

    override suspend fun requestAnalysis() = Unit
    override suspend fun requestReanalysis(photoId: String) =
        ReanalysisRequestResult.PhotoMissing
    var cancelCount = 0
    var cancelFailure: Throwable? = null

    override suspend fun cancel() {
        cancelCount += 1
        cancelFailure?.let { throw it }
    }
    override fun registerDailyAnalysis() = Unit
}

private class FakeCharacterMutations : CharacterMutations {
    var assignmentFailure: Throwable? = null
    var creationFailure: Throwable? = null

    override suspend fun assignToCharacter(groupId: String, characterId: Long) {
        assignmentFailure?.let { throw it }
    }

    override suspend fun createCharacter(groupId: String, label: String) {
        creationFailure?.let { throw it }
    }
}
