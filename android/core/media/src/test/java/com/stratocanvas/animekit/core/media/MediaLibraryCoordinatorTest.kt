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
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaLibraryCoordinatorTest {
    private val clock = Clock.fixed(Instant.ofEpochMilli(10_000), ZoneOffset.UTC)

    @Test
    fun fullAccessEstablishesBaselineAndHandlesSameTimestampWithoutDuplicates() = runBlocking {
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
            setOf("existing", "new"),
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
        val uri = "content://cloud.provider/image/7"
        source.pickerAssets[uri] = pickerPhoto("picker-cloud", uri)
        source.grantFailures += uri
        val coordinator = MediaLibraryCoordinator(repository, source, clock)

        val result = coordinator.importPickerUris(listOf(uri, uri))
        coordinator.refresh()

        assertEquals(1, result.importedCount)
        assertTrue(result.failures.isEmpty())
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
        val pickerUri = "content://media/picker/selected"
        source.pickerAssets[pickerUri] = existing.copy(
            id = "picker-result-id",
            contentUri = pickerUri,
            origin = PhotoOrigin.PhotoPicker,
        )

        MediaLibraryCoordinator(repository, source, clock).importPickerUris(listOf(pickerUri))

        val restored = repository.snapshot().photos.single()
        assertEquals(existing.id, restored.id)
        assertEquals(pickerUri, restored.contentUri)
        assertEquals(PhotoOrigin.PhotoPicker, restored.origin)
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
        source.availabilityById["selected"] = PhotoAvailability.Available
        coordinator.refresh()

        assertEquals(
            PhotoAvailability.Available,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun pickerOnlyLibraryRestoresAcrossCoordinatorRestartAndMarksMissingOriginal() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val source = FakeMediaSourceRepository(access = PhotoLibraryAccess.Denied)
        val uri = "content://cloud.provider/image/8"
        source.pickerAssets[uri] = pickerPhoto("picker-restart", uri)

        MediaLibraryCoordinator(repository, source, clock).importPickerUris(listOf(uri))
        MediaLibraryCoordinator(repository, source, clock).refresh()

        assertEquals(listOf("picker-restart"), repository.snapshot().photos.map(PhotoAsset::id))

        source.availabilityById["picker-restart"] = PhotoAvailability.Missing
        MediaLibraryCoordinator(repository, source, clock).refresh()

        assertEquals(
            PhotoAvailability.Missing,
            repository.snapshot().photos.single().availability,
        )
    }

    @Test
    fun openingDeletedOriginalMarksPhotoMissingWithoutDeletingIt() = runBlocking {
        val repository = FakeAnimeKitRepository()
        val photo = pickerPhoto("deleted-picker", "content://picker/deleted")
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

    private fun pickerPhoto(id: String, uri: String) = PhotoAsset(
        id = id,
        contentUri = uri,
        origin = PhotoOrigin.PhotoPicker,
        mediaStoreVolume = null,
        mediaStoreId = null,
        displayName = null,
        mimeType = "image/jpeg",
        width = null,
        height = null,
        sizeBytes = null,
        dateAddedMillis = 5_000,
        dateModifiedMillis = null,
    )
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
        photos.forEach { photo -> byId[photo.id] = photo }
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
    val pickerAssets = mutableMapOf<String, PhotoAsset>()
    val grantFailures = mutableSetOf<String>()
    val availabilityById = mutableMapOf<String, PhotoAvailability>()
    var openFailure: Throwable? = null

    override fun currentAccess(): PhotoLibraryAccess = access

    override fun permissionsForFullAccessRequest(): List<String> = emptyList()

    override suspend fun queryMediaStore(query: MediaStoreQuery): List<PhotoAsset> =
        if (query.access == PhotoLibraryAccess.Partial || query.cursor == null) {
            media.toList()
        } else {
            val cursor = requireNotNull(query.cursor)
            media.filter { photo ->
                photo.dateAddedMillis > cursor.timestampMillis ||
                    (photo.dateAddedMillis == cursor.timestampMillis &&
                        photo.id !in cursor.processedIdsAtTimestamp)
            }
        }

    override suspend fun resolvePickerUri(contentUri: String): PhotoAsset =
        requireNotNull(pickerAssets[contentUri])

    override fun persistPickerUriPermission(contentUri: String): Boolean =
        contentUri !in grantFailures

    override suspend fun availability(photo: PhotoAsset): PhotoAvailability =
        availabilityById[photo.id] ?: PhotoAvailability.Available

    override fun openOriginal(contentUri: String): InputStream {
        openFailure?.let { error -> throw error }
        return ByteArrayInputStream(contentUri.toByteArray())
    }
}
