package com.stratocanvas.animekit.core.media

import android.util.Log
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.MediaSourceRepository
import com.stratocanvas.animekit.core.domain.MediaStoreQuery
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.domain.PhotoAvailability
import com.stratocanvas.animekit.core.domain.PhotoLibraryAccess
import com.stratocanvas.animekit.core.domain.PhotoOrigin
import com.stratocanvas.animekit.core.domain.SyncCursor
import java.io.FileNotFoundException
import java.io.InputStream
import java.time.Clock
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class PickerImportFailure(
    val contentUri: String,
    val cause: Throwable,
)

data class PickerImportResult(
    val importedCount: Int,
    val failures: List<PickerImportFailure>,
)

class MediaLibraryCoordinator(
    private val repository: AnimeKitRepository,
    private val mediaSource: MediaSourceRepository,
    private val clock: Clock = Clock.systemUTC(),
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    private val started = AtomicBoolean(false)
    private val operationMutex = Mutex()
    private val refreshRequests = Channel<Unit>(Channel.CONFLATED)
    private val mutableSyncCompletions = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val syncCompletions: Flow<Unit> = mutableSyncCompletions.asSharedFlow()

    fun start(scope: CoroutineScope) {
        if (!started.compareAndSet(false, true)) return
        scope.launch {
            for (request in refreshRequests) {
                runCatching { refresh() }
                    .onFailure { error -> Log.e(TAG, "Media library refresh failed", error) }
            }
        }
        scope.launch {
            mediaSource.changes.collect { requestRefresh() }
        }
        requestRefresh()
    }

    fun requestRefresh() {
        refreshRequests.trySend(Unit)
    }

    suspend fun refresh(notifyCompletion: Boolean = true) = withContext(ioDispatcher) {
        operationMutex.withLock {
            val access = mediaSource.currentAccess()
            var cursor = repository.snapshot().syncCursor
            if (cursor == null) {
                cursor = establishBaseline(access)
            }

            val visiblePhotos = when (access) {
                PhotoLibraryAccess.Full -> {
                    val discovered = mediaSource.queryMediaStore(MediaStoreQuery(access, cursor))
                    val merged = mergeWithStoredPhotos(discovered)
                    if (merged.isNotEmpty()) {
                        repository.upsertPhotosAndAdvanceCursor(
                            photos = merged,
                            cursor = cursor.advancedThrough(merged),
                        )
                    }
                    merged
                }

                PhotoLibraryAccess.Partial -> {
                    val selected = mergeWithStoredPhotos(
                        mediaSource.queryMediaStore(MediaStoreQuery(access, null)),
                    )
                    repository.upsertPhotos(selected)
                    selected
                }

                PhotoLibraryAccess.Denied -> emptyList()
            }
            reconcileAvailability(
                access = access,
                visibleIds = visiblePhotos.mapTo(mutableSetOf(), PhotoAsset::id),
            )
        }
        if (notifyCompletion) mutableSyncCompletions.emit(Unit)
    }

    suspend fun importPickerUris(contentUris: List<String>): PickerImportResult =
        withContext(ioDispatcher) {
            val result = operationMutex.withLock {
                if (contentUris.isEmpty()) return@withLock PickerImportResult(0, emptyList())
                val imported = mutableListOf<PhotoAsset>()
                val failures = mutableListOf<PickerImportFailure>()
                contentUris.distinct().forEach { contentUri ->
                    runCatching {
                        val persisted = mediaSource.persistPickerUriPermission(contentUri)
                        val resolved = mediaSource.resolvePickerUri(contentUri).copy(
                            availability = if (persisted) {
                                PhotoAvailability.Available
                            } else {
                                PhotoAvailability.PersistGrantFailed
                            },
                        )
                        mergeWithStoredPhoto(resolved)
                    }.onSuccess(imported::add)
                        .onFailure { error -> failures += PickerImportFailure(contentUri, error) }
                }
                repository.upsertPhotos(imported)
                PickerImportResult(imported.size, failures)
            }
            mutableSyncCompletions.emit(Unit)
            result
        }

    suspend fun openOriginal(photo: PhotoAsset): InputStream = withContext(ioDispatcher) {
        try {
            mediaSource.openOriginal(photo.contentUri)
        } catch (error: SecurityException) {
            repository.updateAvailability(
                mapOf(photo.id to PhotoAvailability.PermissionRevoked),
            )
            throw error
        } catch (error: FileNotFoundException) {
            repository.updateAvailability(mapOf(photo.id to PhotoAvailability.Missing))
            throw error
        }
    }

    private suspend fun establishBaseline(access: PhotoLibraryAccess): SyncCursor {
        val baselineTimestamp = clock.millis().floorToSecond()
        val idsAtBaseline = if (access == PhotoLibraryAccess.Denied) {
            emptySet()
        } else {
            mediaSource.queryMediaStore(
                MediaStoreQuery(
                    access = access,
                    cursor = SyncCursor(baselineTimestamp, emptySet()),
                ),
            )
                .asSequence()
                .filter { it.dateAddedMillis == baselineTimestamp }
                .map(PhotoAsset::id)
                .toSet()
        }
        val cursor = SyncCursor(baselineTimestamp, idsAtBaseline)
        repository.initializeSyncCursor(cursor)
        return repository.snapshot().syncCursor ?: cursor
    }

    private suspend fun mergeWithStoredPhotos(photos: List<PhotoAsset>): List<PhotoAsset> =
        photos.map { mergeWithStoredPhoto(it) }

    private suspend fun mergeWithStoredPhoto(photo: PhotoAsset): PhotoAsset {
        val mediaStoreVolume = photo.mediaStoreVolume
        val mediaStoreId = photo.mediaStoreId
        val stored = if (mediaStoreVolume != null && mediaStoreId != null) {
            repository.findByMediaStoreIdentity(mediaStoreVolume, mediaStoreId)
        } else {
            repository.findByContentUri(photo.contentUri)
        } ?: return photo

        val preservePickerGrant = stored.origin == PhotoOrigin.PhotoPicker &&
            photo.origin != PhotoOrigin.PhotoPicker
        return photo.copy(
            id = stored.id,
            contentUri = if (preservePickerGrant) stored.contentUri else photo.contentUri,
            origin = if (preservePickerGrant) stored.origin else photo.origin,
            displayName = photo.displayName ?: stored.displayName,
            mimeType = photo.mimeType ?: stored.mimeType,
            width = photo.width ?: stored.width,
            height = photo.height ?: stored.height,
            sizeBytes = photo.sizeBytes ?: stored.sizeBytes,
            dateAddedMillis = if (photo.origin == PhotoOrigin.PhotoPicker) {
                stored.dateAddedMillis
            } else {
                photo.dateAddedMillis
            },
            dateModifiedMillis = photo.dateModifiedMillis ?: stored.dateModifiedMillis,
            processingState = stored.processingState,
            availability = if (preservePickerGrant &&
                stored.availability == PhotoAvailability.PersistGrantFailed
            ) {
                stored.availability
            } else {
                photo.availability
            },
        )
    }

    private suspend fun reconcileAvailability(
        access: PhotoLibraryAccess,
        visibleIds: Set<String>,
    ) {
        val updates = buildMap {
            repository.snapshot().photos.forEach { photo ->
                val availability = when {
                    photo.origin == PhotoOrigin.PhotoPicker -> {
                        val current = mediaSource.availability(photo)
                        if (photo.availability == PhotoAvailability.PersistGrantFailed &&
                            current == PhotoAvailability.Available
                        ) {
                            PhotoAvailability.PersistGrantFailed
                        } else {
                            current
                        }
                    }
                    access == PhotoLibraryAccess.Denied -> PhotoAvailability.PermissionRevoked
                    access == PhotoLibraryAccess.Partial && photo.id !in visibleIds ->
                        PhotoAvailability.PermissionRevoked

                    access == PhotoLibraryAccess.Partial -> PhotoAvailability.Available
                    else -> mediaSource.availability(photo)
                }
                if (availability != photo.availability) put(photo.id, availability)
            }
        }
        repository.updateAvailability(updates)
    }

    private companion object {
        const val TAG = "MediaLibraryCoordinator"
        const val MILLIS_PER_SECOND = 1_000L
    }
}

private fun Long.floorToSecond(): Long = this - (this % 1_000L)
