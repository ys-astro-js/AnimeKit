package com.stratocanvas.animekit

import android.content.ContentResolver
import android.content.Context
import androidx.core.net.toUri
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.work.WorkManager
import androidx.work.WorkerFactory
import com.stratocanvas.animekit.core.analysis.AnalysisCoordinator
import com.stratocanvas.animekit.core.analysis.AndroidAnalysisImageDecoder
import com.stratocanvas.animekit.core.analysis.CharacterDataCoordinator
import com.stratocanvas.animekit.core.analysis.CharacterOrganizationService
import com.stratocanvas.animekit.core.analysis.DuplicateScanCoordinator
import com.stratocanvas.animekit.core.analysis.DuplicateScanProcessor
import com.stratocanvas.animekit.core.analysis.PhotoAnalysisProcessor
import com.stratocanvas.animekit.core.analysis.UnresolvedReviewRefresher
import com.stratocanvas.animekit.core.analysis.WorkManagerAnalysisCoordinator
import com.stratocanvas.animekit.core.analysis.WorkManagerAnalysisWorkQueue
import com.stratocanvas.animekit.core.analysis.WorkManagerDuplicateScanCoordinator
import com.stratocanvas.animekit.core.database.AnimeKitStoreFactory
import com.stratocanvas.animekit.core.domain.AnimeKitDataRepository
import com.stratocanvas.animekit.core.domain.CharacterDataOperations
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.DuplicateScanState
import com.stratocanvas.animekit.core.domain.ExclusiveOperationLock
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.media.AndroidMediaSourceRepository
import com.stratocanvas.animekit.core.media.MediaLibraryCoordinator
import com.stratocanvas.animekit.core.media.MediaLibraryStatus
import com.stratocanvas.animekit.core.ml.AndroidInferenceEngine
import com.stratocanvas.animekit.core.ml.InferenceEngine
import com.stratocanvas.animekit.core.ml.MlContract
import com.stratocanvas.animekit.core.domain.PhotoViewerSourceKey
import com.stratocanvas.animekit.navigation.AlbumsRoute
import com.stratocanvas.animekit.navigation.AnimeKitRoute
import com.stratocanvas.animekit.feature.albums.CharacterDetailViewModel
import com.stratocanvas.animekit.feature.duplicates.DuplicateImagesViewModel
import com.stratocanvas.animekit.feature.review.AssignmentViewModel
import com.stratocanvas.animekit.feature.review.ReviewViewModel
import com.stratocanvas.animekit.feature.settings.CharacterDataFileAccess
import com.stratocanvas.animekit.feature.settings.SettingsViewModel
import com.stratocanvas.animekit.feature.viewer.PhotoViewerViewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn

interface DestinationViewModelFactories {
    fun characterDetail(characterId: Long): ViewModelProvider.Factory

    fun review(anchorHeadIds: Set<String> = emptySet()): ViewModelProvider.Factory

    fun assignment(headIds: Set<String>): ViewModelProvider.Factory

    fun photoViewer(source: PhotoViewerSourceKey): ViewModelProvider.Factory

    fun duplicateImages(): ViewModelProvider.Factory

    fun settings(): ViewModelProvider.Factory
}

interface AppContainer {
    val initialBackStack: List<AnimeKitRoute>
    val repository: AnimeKitDataRepository
    val mediaSourceRepository: MediaSourceRepository
    val mediaLibraryCoordinator: MediaLibraryCoordinator
    val inferenceEngine: InferenceEngine
    val analysisCoordinator: AnalysisCoordinator
    val duplicateScanCoordinator: DuplicateScanCoordinator
    val characterOrganizationService: CharacterOrganizationService
    val characterDataOperations: CharacterDataOperations
    val destinationViewModelFactories: DestinationViewModelFactories
    val workerFactory: WorkerFactory
}

class DefaultAppContainer(context: Context) : AppContainer {
    private val containerScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val exclusiveLock = ExclusiveOperationLock()
    private val fileAccess = AndroidCharacterDataFileAccess(context.applicationContext.contentResolver)

    override val initialBackStack: List<AnimeKitRoute> = listOf(AlbumsRoute)
    override val repository: AnimeKitDataRepository =
        AnimeKitStoreFactory.createRepository(context.applicationContext)
    override val mediaSourceRepository: MediaSourceRepository =
        AndroidMediaSourceRepository(context.applicationContext)
    override val mediaLibraryCoordinator = MediaLibraryCoordinator(
        repository = repository,
        mediaSource = mediaSourceRepository,
        exclusiveLock = exclusiveLock,
    )
    override val inferenceEngine: InferenceEngine by lazy {
        AndroidInferenceEngine(context.applicationContext)
    }
    private val analysisProcessor: PhotoAnalysisProcessor by lazy {
        PhotoAnalysisProcessor(
            repository = repository,
            inference = inferenceEngine,
            imageDecoder = AndroidAnalysisImageDecoder(context.contentResolver),
        )
    }
    private val duplicateScanProcessor: DuplicateScanProcessor by lazy {
        DuplicateScanProcessor(
            repository = repository,
            imageDecoder = AndroidAnalysisImageDecoder(
                contentResolver = context.contentResolver,
                maxImageSidePixels = DuplicateScanContract.MAX_IMAGE_SIDE_PIXELS,
            ),
        )
    }
    override val analysisCoordinator: AnalysisCoordinator by lazy {
        WorkManagerAnalysisCoordinator(
            workManager = WorkManager.getInstance(context.applicationContext),
            repository = repository,
            exclusiveLock = exclusiveLock,
        )
    }
    override val duplicateScanCoordinator: DuplicateScanCoordinator by lazy {
        WorkManagerDuplicateScanCoordinator(
            workManager = WorkManager.getInstance(context.applicationContext),
            repository = repository,
            exclusiveLock = exclusiveLock,
        )
    }
    override val characterOrganizationService: CharacterOrganizationService by lazy {
        CharacterOrganizationService(repository, inferenceEngine)
    }
    private val busyState: StateFlow<Boolean> = combine(
        exclusiveLock.isHeld,
        repository.latestAnalysisRun,
        repository.scanState,
        mediaLibraryCoordinator.status,
    ) { held, run, scan, media ->
        held ||
            run?.isActive == true ||
            scan is DuplicateScanState.Scanning ||
            media is MediaLibraryStatus.InitialSyncing ||
            media is MediaLibraryStatus.Refreshing
    }.stateIn(
        scope = containerScope,
        started = SharingStarted.Eagerly,
        initialValue = true,
    )
    override val characterDataOperations: CharacterDataOperations by lazy {
        CharacterDataCoordinator(
            repository = repository,
            exclusiveLock = exclusiveLock,
            isExternallyBusy = {
                val run = repository.latestAnalysisRun.first()
                val scan = repository.scanState.first()
                val media = mediaLibraryCoordinator.status.value
                run?.isActive == true ||
                    scan is DuplicateScanState.Scanning ||
                    media is MediaLibraryStatus.InitialSyncing ||
                    media is MediaLibraryStatus.Refreshing
            },
            busy = busyState,
            libraryReset = mediaLibraryCoordinator,
            workQueue = WorkManagerAnalysisWorkQueue(
                WorkManager.getInstance(context.applicationContext),
            ),
            reviewRefresh = {
                UnresolvedReviewRefresher(repository, inferenceEngine).refresh()
            },
            embeddingModelVersion = MlContract.EMBEDDING_MODEL_VERSION,
        )
    }
    override val destinationViewModelFactories: DestinationViewModelFactories =
        object : DestinationViewModelFactories {
            override fun characterDetail(characterId: Long): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        CharacterDetailViewModel(
                            characterId = characterId,
                            albumsRepository = repository,
                            organizationService = characterOrganizationService,
                        )
                    }
                }

            override fun review(anchorHeadIds: Set<String>): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        ReviewViewModel(
                            albumsRepository = repository,
                            organizationService = characterOrganizationService,
                            anchorHeadIds = anchorHeadIds,
                            latestAnalysisRun = repository.latestAnalysisRun,
                        )
                    }
                }

            override fun assignment(headIds: Set<String>): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        AssignmentViewModel(
                            headIds = headIds,
                            albumsRepository = repository,
                            organizationService = characterOrganizationService,
                        )
                    }
                }

            override fun photoViewer(source: PhotoViewerSourceKey): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        PhotoViewerViewModel(
                            source = source,
                            repository = repository,
                            organizationService = characterOrganizationService,
                            analysisCoordinator = analysisCoordinator,
                        )
                    }
                }

            override fun duplicateImages(): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        DuplicateImagesViewModel(
                            albumsRepository = repository,
                            scanCoordinator = duplicateScanCoordinator,
                        )
                    }
                }

            override fun settings(): ViewModelProvider.Factory =
                viewModelFactory {
                    initializer {
                        SettingsViewModel(
                            operations = characterDataOperations,
                            fileAccess = fileAccess,
                            embeddingModelVersion = MlContract.EMBEDDING_MODEL_VERSION,
                        )
                    }
                }
        }
    override val workerFactory: WorkerFactory = AnimeKitWorkerFactory(
        repository = repository,
        processor = { analysisProcessor },
        duplicateScanProcessor = { duplicateScanProcessor },
        mediaLibraryCoordinator = mediaLibraryCoordinator,
        analysisCoordinator = { analysisCoordinator },
    )
}

internal class AndroidCharacterDataFileAccess(
    private val contentResolver: ContentResolver,
) : CharacterDataFileAccess {
    override fun read(uri: String): ByteArray =
        contentResolver.openInputStream(uri.toUri())?.use { input -> input.readBytes() }
            ?: error("Unable to read character data")

    override fun write(uri: String, bytes: ByteArray) {
        contentResolver.openOutputStream(uri.toUri())?.use { output ->
            output.write(bytes)
            output.flush()
        } ?: error("Unable to write character data")
    }
}
