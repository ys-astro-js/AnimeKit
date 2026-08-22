package com.stratocanvas.animekit.core.media

import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.DetectedHead
import com.stratocanvas.animekit.core.domain.LibrarySnapshot
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.PhotoProcessingState
import com.stratocanvas.animekit.core.domain.SyncCursor
import java.io.ByteArrayInputStream
import java.io.FileNotFoundException
import java.io.InputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaLibraryCoordinatorTest {
    private val clock = Clock.fixed(Instant.ofEpochMilli(10_000), ZoneOffset.UTC)

    @Test
    fun initialRefreshFailureIsExposedAndCanBeRetried() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full).apply {
            queryFailure = IllegalStateException("query failed")
        }
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        assertEquals(MediaLibraryStatus.InitialSyncing, coordinator.status.value)
        runCatching { coordinator.refresh() }

        assertTrue(coordinator.status.value is MediaLibraryStatus.Failed)

        source.queryFailure = null
        coordinator.refresh()

        assertEquals(MediaLibraryStatus.Ready, coordinator.status.value)
    }

    @Test
    fun startRestoresPersistedLibraryBeforeBackgroundRefreshCompletes() = runBlocking {
        val repository = FakeAnimeKitRepository().apply {
            upsertPhotos(listOf(mediaPhoto("stored", 1_000)))
        }
        val refreshGate = CompletableDeferred<Unit>()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full).apply {
            queryGate = refreshGate
        }
        val coordinator = MediaLibraryCoordinator(
            repository = repository,
            mediaSource = source,
            clock = clock,
            ioDispatcher = Dispatchers.Unconfined,
        )
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        try {
            coordinator.start(scope)

            assertEquals(MediaLibraryStatus.Refreshing, coordinator.status.value)

            refreshGate.complete(Unit)

            assertEquals(MediaLibraryStatus.Ready, coordinator.status.value)
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun fullAccessKeepsBaselineAndHandlesSameTimestampWithoutDuplicates() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Full,
            media = mutableListOf(mediaPhoto("existing", 10_000)),
        )
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.refresh()

        assertTrue(repository.snapshot().photos.isEmpty())
        assertEquals(setOf("existing"), repository.snapshot().syncCursor?.processedIdsAtTimestamp)

        source.media += mediaPhoto("new", 10_000)
        coordinator.refresh()
        coordinator.refresh()

        assertEquals(listOf("new"), repository.snapshot().photos.map(PhotoAsset::id))
        assertEquals(
            setOf("existing"),
            repository.snapshot().syncCursor?.processedIdsAtTimestamp,
        )
    }

    @Test
    fun partialAccessImportsEverySelectedPhotoRegardlessOfBaseline() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val selected = mediaPhoto("old-selected", 1_000).copy(
            origin = PhotoOrigin.PartialSelection,
        )
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Partial,
            media = mutableListOf(selected),
        )

        MediaLibraryCoordinator(repository, source, clock).refresh()

        assertEquals(listOf(selected), repository.snapshot().photos)
        assertEquals(10_000L, repository.snapshot().syncCursor?.timestampMillis)
    }

    @Test
    fun pickerImportIsIdempotentForCloudUrisAndReportsGrantFailure() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        val uri = cloudPickerUri("cloud.provider", "7")
        source.pickerMetadata[uri] = PickerMetadata(displayName = "cloud.jpg")
        source.grantFailures += uri
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        val result = coordinator.importPickerUris(listOf(uri, uri))
        coordinator.refresh()

        assertEquals(0, result.importedCount)
        assertEquals(1, result.failures.size)
        assertTrue(result.failures.single().cause is PickerPermissionNotPersistedException)
        assertEquals(1, repository.snapshot().photos.size)
        assertEquals(
            PhotoAvailability.PersistGrantFailed,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun pickerMediaStoreIdentityMergesWithExistingPhotoAndKeepsGrantUri() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val existing = mediaPhoto("existing-media-id", 1_000)
        repository.upsertPhotos(listOf(existing))
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        val pickerUri = localPickerUri("selected")
        source.media += existing
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(existing))

        MediaLibraryCoordinator(repository, source, clock).importPickerUris(listOf(pickerUri))

        val restored = repository.snapshot().photos.single()
        assertEquals(existing.id, restored.id)
        assertEquals(pickerUri, restored.contentUri)
        assertEquals(PhotoOrigin.PhotoPicker, restored.origin)
    }

    @Test
    fun pickerGrantFailureDoesNotDowngradeAnAvailableMediaSourcePhoto() = runBlocking {
        listOf(PhotoOrigin.MediaStore, PhotoOrigin.PartialSelection).forEach { origin ->
            val existing = mediaPhoto("existing-$origin", 1_000).copy(origin = origin)
            val repository = FakeAnimeKitRepository().apply {
                upsertPhotos(listOf(existing))
            }
            val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
            val pickerUri = localPickerUri("failed-$origin")
            source.media += existing
            source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(existing))
            source.grantFailures += pickerUri

            val result = MediaLibraryCoordinator(repository, source, clock)
                .importPickerUris(listOf(pickerUri))

            assertEquals(0, result.importedCount)
            assertEquals(1, result.failures.size)
            assertEquals(existing, repository.snapshot().photos.single())
        }
    }

    @Test
    fun fullAccessDiscoveredPhotoSelectedAgainThroughPickerKeepsOneRow() = runBlocking {
        val repository = FakeAnimeKitRepository()
        repository.initializeSyncCursor(SyncCursor(10_000, emptySet()))
        val discovered = mediaPhoto("new-local", 11_000)
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Full,
            media = mutableListOf(discovered),
        )
        val pickerUri = localPickerUri("new-local")
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(discovered))
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.refresh()
        coordinator.importPickerUris(listOf(pickerUri))

        assertEquals(1, repository.snapshot().photos.size)
        assertEquals(pickerUri, repository.snapshot().photos.single().contentUri)
    }

    @Test
    fun fullAccessRefreshRecoversExistingLocalPickerMediaStoreIdentity() = runBlocking {
        val repository = FakeAnimeKitRepository()
        repository.initializeSyncCursor(SyncCursor(10_000, emptySet()))
        val mediaPhoto = mediaPhoto("existing-local", 1_000)
        val pickerUri = localPickerUri("existing-local")
        val pickerPhoto = PickerAssetResolver.resolve(
            contentUri = pickerUri,
            metadata = PickerMetadata(displayName = "existing-local.jpg"),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
        )
        repository.upsertPhotos(listOf(pickerPhoto))
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Full,
            media = mutableListOf(mediaPhoto),
        )
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(mediaPhoto))

        MediaLibraryCoordinator(repository, source, clock).refresh()

        val recovered = repository.snapshot().photos.single()
        assertEquals(pickerPhoto.id, recovered.id)
        assertEquals(pickerUri, recovered.contentUri)
        assertEquals(mediaPhoto.mediaStoreVolume, recovered.mediaStoreVolume)
        assertEquals(mediaPhoto.mediaStoreId, recovered.mediaStoreId)
    }

    @Test
    fun fullAccessRefreshConsolidatesExistingMediaAndPickerRows() = runBlocking {
        val repository = FakeAnimeKitRepository()
        repository.initializeSyncCursor(SyncCursor(10_000, emptySet()))
        val mediaPhoto = mediaPhoto("existing-local", 1_000)
        val pickerUri = localPickerUri("existing-local")
        val pickerPhoto = PickerAssetResolver.resolve(
            contentUri = pickerUri,
            metadata = PickerMetadata(displayName = "existing-local.jpg"),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
        ).copy(processingState = PhotoProcessingState.Processed)
        repository.upsertPhotos(listOf(mediaPhoto, pickerPhoto))
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Full,
            media = mutableListOf(mediaPhoto),
        )
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(mediaPhoto))

        MediaLibraryCoordinator(repository, source, clock).refresh()

        val recovered = repository.snapshot().photos.single()
        assertEquals(mediaPhoto.id, recovered.id)
        assertEquals(pickerUri, recovered.contentUri)
        assertEquals(PhotoOrigin.PhotoPicker, recovered.origin)
        assertEquals(PhotoProcessingState.Processed, recovered.processingState)
    }

    @Test
    fun partialAccessPhotoSelectedAgainThroughPickerKeepsOneRow() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val selected = mediaPhoto("partial-local", 1_000).copy(
            origin = PhotoOrigin.PartialSelection,
        )
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Partial,
            media = mutableListOf(selected),
        )
        val pickerUri = localPickerUri("partial-local")
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(selected))
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.refresh()
        coordinator.importPickerUris(listOf(pickerUri))

        assertEquals(1, repository.snapshot().photos.size)
        assertEquals(PhotoOrigin.PhotoPicker, repository.snapshot().photos.single().origin)
    }

    @Test
    fun differentCloudPickerUrisRemainSeparateRows() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        val firstUri = cloudPickerUri("cloud.provider", "1")
        val secondUri = cloudPickerUri("cloud.provider", "2")
        source.pickerMetadata[firstUri] = PickerMetadata(dataPath = "/same/cache/path")
        source.pickerMetadata[secondUri] = PickerMetadata(dataPath = "/same/cache/path")

        MediaLibraryCoordinator(repository, source, clock)
            .importPickerUris(listOf(firstUri, secondUri))

        val photos = repository.snapshot().photos
        assertEquals(2, photos.size)
        assertNotEquals(photos[0].id, photos[1].id)
    }

    @Test
    fun permissionRevocationAndRegrantUpdateAvailabilityWithoutDeletingRows() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(
            access = PhotoLibraryAccess.Partial,
            media = mutableListOf(mediaPhoto("selected", 1_000)),
        )
        val coordinator = MediaLibraryCoordinator(repository, source, clock)
        coordinator.refresh()

        source.access = PhotoLibraryAccess.Denied
        coordinator.refresh()

        assertEquals(1, repository.snapshot().photos.size)
        assertEquals(
            PhotoAvailability.PermissionRevoked,
            repository.snapshot().photos.single().availability,
        )

        source.access = PhotoLibraryAccess.Full
        coordinator.refresh()

        assertEquals(
            PhotoAvailability.Available,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun refreshPreservesPickerFailureUntilTheUriIsOpenedAgain() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        val uri = cloudPickerUri("cloud.provider", "8")
        source.pickerMetadata[uri] = PickerMetadata(displayName = "restart.jpg")

        MediaLibraryCoordinator(repository, source, clock).importPickerUris(listOf(uri))
        repository.updateAvailability(
            mapOf(repository.snapshot().photos.single().id to PhotoAvailability.Missing),
        )
        MediaLibraryCoordinator(repository, source, clock).refresh()

        assertEquals(
            PhotoAvailability.Missing,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun fullRefreshPreservesPickerGrantFailureForMatchingMediaStorePhoto() = runBlocking {
        val repository = FakeAnimeKitRepository()
        repository.initializeSyncCursor(SyncCursor(10_000, emptySet()))
        val discovered = mediaPhoto("grant-failed", 11_000)
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full)
        source.media += discovered
        val pickerUri = localPickerUri("grant-failed")
        source.pickerMetadata[pickerUri] = PickerMetadata(dataPath = pickerDataPath(discovered))
        source.grantFailures += pickerUri
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.importPickerUris(listOf(pickerUri))
        coordinator.refresh()

        val photo = repository.snapshot().photos.single()
        assertEquals(pickerUri, photo.contentUri)
        assertEquals(PhotoOrigin.PhotoPicker, photo.origin)
        assertEquals(PhotoAvailability.PersistGrantFailed, photo.availability)
    }

    @Test
    fun fullRefreshMarksStoredMediaMissingWithoutOpeningEveryOriginal() = runBlocking {
        val repository = FakeAnimeKitRepository()
        repository.initializeSyncCursor(SyncCursor(10_000, emptySet()))
        repository.upsertPhotos(
            listOf(
                mediaPhoto("stored", 1_000).copy(
                    availability = PhotoAvailability.PermissionRevoked,
                ),
            ),
        )
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full)
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.refresh()

        assertEquals(0, source.openOriginalCalls)
        assertEquals(
            PhotoAvailability.Missing,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun fullRefreshRestoresMissingPhotoOnlyWhenItExistsAgain() = runBlocking {
        val photo = mediaPhoto("stored", 1_000)
        val repository = FakeAnimeKitRepository().apply {
            initializeSyncCursor(SyncCursor(10_000, emptySet()))
            upsertPhotos(listOf(photo.copy(availability = PhotoAvailability.Missing)))
        }
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full)
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        coordinator.refresh()
        assertEquals(PhotoAvailability.Missing, repository.snapshot().photos.single().availability)

        source.media += photo
        coordinator.refresh()

        assertEquals(
            PhotoAvailability.Available,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun queuedRefreshCannotExposeReadyWhileItsIoIsStillRunning() = runBlocking {
        val repository = FakeAnimeKitRepository().apply {
            initializeSyncCursor(SyncCursor(10_000, emptySet()))
        }
        val firstInventoryGate = CompletableDeferred<Unit>()
        val secondRefreshGate = CompletableDeferred<Unit>()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Full).apply {
            queryGates += CompletableDeferred(Unit)
            queryGates += firstInventoryGate
            queryGates += secondRefreshGate
        }
        val coordinator = MediaLibraryCoordinator(
            repository = repository,
            mediaSource = source,
            clock = clock,
            ioDispatcher = Dispatchers.Unconfined,
        )

        val first = launch(Dispatchers.Unconfined) { coordinator.refresh() }
        val second = launch(Dispatchers.Unconfined) { coordinator.refresh() }
        firstInventoryGate.complete(Unit)
        first.join()

        assertEquals(MediaLibraryStatus.Refreshing, coordinator.status.value)

        secondRefreshGate.complete(Unit)
        second.join()
        assertEquals(MediaLibraryStatus.Ready, coordinator.status.value)
    }

    @Test
    fun openingDeletedOriginalMarksPhotoMissingWithoutDeletingIt() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val photo = PickerAssetResolver.resolve(
            contentUri = cloudPickerUri("cloud.provider", "deleted"),
            metadata = PickerMetadata(),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
        )
        repository.upsertPhotos(listOf(photo))
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        source.openFailure = FileNotFoundException(photo.contentUri)
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        runCatching { coordinator.openOriginal(photo) }

        assertEquals(1, repository.snapshot().photos.size)
        assertEquals(
            PhotoAvailability.Missing,
            repository.snapshot().photos.single().availability,
        )
    }

    private fun mediaPhoto(id: String, dateAddedMillis: Long) = PhotoAsset(
        id = id,
        contentUri = "content://media/external/images/media/$id",
        origin = PhotoOrigin.MediaStore,
        mediaStoreVolume = "external",
        mediaStoreId = id.hashCode().toLong(),
        displayName = "$id.jpg",
        mimeType = "image/jpeg",
        width = 100,
        height = 100,
        sizeBytes = 1_000,
        dateAddedMillis = dateAddedMillis,
        dateModifiedMillis = dateAddedMillis,
    )

    private fun localPickerUri(id: String) =
        "content://media/picker/0/com.android.providers.media.photopicker/media/$id"

    private fun pickerDataPath(photo: PhotoAsset) =
        "/sdcard/.transforms/synthetic/picker/0/" +
            "com.android.providers.media.photopicker/media/${photo.mediaStoreId}.jpg"

    private fun cloudPickerUri(authority: String, id: String) =
        "content://media/picker/0/$authority/media/$id"
}

private class FakeAnimeKitRepository : AnimeKitRepository {
    private val photoState = MutableStateFlow<List<PhotoAsset>>(emptyList())
    private var cursor: SyncCursor? = null

    override val photos: Flow<List<PhotoAsset>> = photoState

    override suspend fun snapshot(): LibrarySnapshot = LibrarySnapshot(photoState.value, cursor)

    override suspend fun findByMediaStoreIdentity(
        volume: String,
        mediaStoreId: Long,
    ): PhotoAsset? = photoState.value.firstOrNull {
        it.mediaStoreVolume == volume && it.mediaStoreId == mediaStoreId
    }

    override suspend fun findByContentUri(contentUri: String): PhotoAsset? =
        photoState.value.firstOrNull { it.contentUri == contentUri }

    override suspend fun initializeSyncCursor(cursor: SyncCursor): Boolean {
        if (this.cursor != null) return false
        this.cursor = cursor
        return true
    }

    override suspend fun upsertPhotos(photos: List<PhotoAsset>) {
        val byId = photoState.value.associateByTo(linkedMapOf(), PhotoAsset::id)
        photos.forEach { photo ->
            val contentOwner = byId.values.firstOrNull { stored ->
                stored.contentUri == photo.contentUri
            }
            val identityOwner = byId.values.firstOrNull { stored ->
                stored.mediaStoreVolume != null &&
                    stored.mediaStoreVolume == photo.mediaStoreVolume &&
                    stored.mediaStoreId == photo.mediaStoreId
            }
            if (contentOwner != null && identityOwner?.id == photo.id &&
                contentOwner.id != identityOwner.id &&
                contentOwner.origin == PhotoOrigin.PhotoPicker
            ) {
                byId.remove(contentOwner.id)
            }
            byId[photo.id] = photo
        }
        photoState.value = byId.values.sortedWith(compareBy(PhotoAsset::dateAddedMillis, PhotoAsset::id))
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
    ) {
        photoState.value = photoState.value.map { photo ->
            if (photo.id == photoId) photo.copy(processingState = processingState) else photo
        }
    }

    override suspend fun updateAvailability(updates: Map<String, PhotoAvailability>) {
        photoState.value = photoState.value.map { photo ->
            updates[photo.id]?.let { photo.copy(availability = it) } ?: photo
        }
    }
}

private class FakeMediaSourceRepository(
    var access: PhotoLibraryAccess,
    val media: MutableList<PhotoAsset> = mutableListOf(),
) : MediaSourceRepository {
    override val changes: Flow<Unit> = emptyFlow()
    val pickerMetadata = mutableMapOf<String, PickerMetadata>()
    val grantFailures = mutableSetOf<String>()
    var openOriginalCalls = 0
    var openFailure: Throwable? = null
    var queryFailure: Throwable? = null
    var queryGate: CompletableDeferred<Unit>? = null
    val queryGates = ArrayDeque<CompletableDeferred<Unit>>()

    override fun currentAccess(): PhotoLibraryAccess = access

    override fun permissionsForFullAccessRequest(): List<String> = emptyList()

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> {
        queryGates.removeFirstOrNull()?.await()
        queryGate?.await()
        return queryFailure?.let { error -> throw error }
            ?: if (query.access == PhotoLibraryAccess.Partial || query.cursor == null) {
            media.toList()
        } else {
            val cursor = requireNotNull(query.cursor)
            media.filter { photo ->
                photo.dateAddedMillis > cursor.timestampMillis ||
                    (photo.dateAddedMillis == cursor.timestampMillis &&
                        photo.id !in cursor.processedIdsAtTimestamp)
            }
        }
    }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset =
        PickerAssetResolver.resolve(
            contentUri = contentUri,
            metadata = requireNotNull(pickerMetadata[contentUri]),
            fallbackMimeType = "image/jpeg",
            nowMillis = 10_000,
            findLocalMediaStoreIdentity = { mediaStoreId ->
                media.firstOrNull { photo -> photo.mediaStoreId == mediaStoreId }
                    ?.let { photo ->
                        MediaStoreIdentity(
                            volume = requireNotNull(photo.mediaStoreVolume),
                            id = requireNotNull(photo.mediaStoreId),
                        )
                    }
            },
        )

    override fun persistPickerUriPermission(contentUri: String): Boolean =
        contentUri !in grantFailures

    override fun openOriginal(contentUri: String): InputStream {
        openOriginalCalls += 1
        openFailure?.let { error -> throw error }
        return ByteArrayInputStream(contentUri.toByteArray())
    }
}
