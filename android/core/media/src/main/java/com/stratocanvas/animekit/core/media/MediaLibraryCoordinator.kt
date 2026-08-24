package com.stratocanvas.animekit.core.media

import android.util.Log
import com.stratocanvas.animekit.core.domain.AnimeKitRepository
import com.stratocanvas.animekit.core.domain.ExclusiveOperationLock
import com.stratocanvas.animekit.core.domain.LibraryResetHost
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
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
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

class PickerPermissionNotPersistedException(contentUri: String) :
    IllegalStateException("Read permission could not be persisted for $contentUri")

sealed interface MediaLibraryStatus {
    data object InitialSyncing : MediaLibraryStatus
    data object Refreshing : MediaLibraryStatus
    data object Ready : MediaLibraryStatus
    data class Failed(val cause: Throwable) : MediaLibraryStatus
}

class MediaLibraryCoordinator(
    private val repository: AnimeKitRepository,
    private val mediaSource: MediaSourceRepository,
    private val clock: Clock = Clock.systemUTC(),
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val onRefreshFailure: (Throwable) -> Unit = { error ->
        Log.e(TAG, "Media library refresh failed", error)
    },
    private val exclusiveLock: ExclusiveOperationLock? = null,
) : LibraryResetHost {
    private val started = AtomicBoolean(false)
    private val completedInitialSync = AtomicBoolean(false)
    private val operationMutex = Mutex()
    private val refreshRequests = Channel<Unit>(Channel.CONFLATED)
    private val mutableSyncCompletions = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    private val mutableStatus = MutableStateFlow<MediaLibraryStatus>(
        MediaLibraryStatus.InitialSyncing,
    )
    val syncCompletions: Flow<Unit> = mutableSyncCompletions.asSharedFlow()
    val status: StateFlow<MediaLibraryStatus> = mutableStatus.asStateFlow()

    fun start(scope: CoroutineScope) {
        if (!started.compareAndSet(false, true)) return
        scope.launch {
            for (request in refreshRequests) {
                runCatching { refresh() }
                    .onFailure(onRefreshFailure)
            }
        }
        scope.launch {
            mediaSource.changes.collect { requestRefresh() }
        }
        scope.launch {
            restorePersistedLibraryStatus()
            requestRefresh()
        }
    }

    fun requestRefresh() {
        refreshRequests.trySend(Unit)
    }

    private suspend fun restorePersistedLibraryStatus() {
        runCatching {
            operationMutex.withLock {
                val hasPersistedLibrary = repository.snapshot().let { snapshot ->
                    snapshot.syncCursor != null || snapshot.photos.isNotEmpty()
                }
                if (hasPersistedLibrary) {
                    completedInitialSync.set(true)
                    mutableStatus.compareAndSet(
                        expect = MediaLibraryStatus.InitialSyncing,
                        update = MediaLibraryStatus.Ready,
                    )
                }
            }
        }
            .onFailure(onRefreshFailure)
    }

    suspend fun refresh(notifyCompletion: Boolean = true) = withContext(ioDispatcher) {
        withExclusive {
            operationMutex.withLock {
            mutableStatus.value = if (completedInitialSync.get()) {
                MediaLibraryStatus.Refreshing
            } else {
                MediaLibraryStatus.InitialSyncing
            }
            try {
                val access = mediaSource.currentAccess()
                val snapshot = repository.snapshot()
                var cursor = snapshot.syncCursor
                if (cursor == null) {
                    cursor = establishBaseline(access)
                }

                val visibleIds = when (access) {
                    PhotoLibraryAccess.Full -> {
                        val recoveredPickerPhotos = recoverLocalPickerMediaStoreIdentities(
                            snapshot.photos,
                        )
                        if (recoveredPickerPhotos.isNotEmpty()) {
                            repository.upsertPhotos(recoveredPickerPhotos)
                        }
                        val currentPhotos = if (recoveredPickerPhotos.isEmpty()) {
                            snapshot.photos
                        } else {
                            repository.snapshot().photos
                        }
                        val discoveryCursor = cursor.stableDiscoveryCursor(currentPhotos)
                        val knownPhotoIds = currentPhotos.mapTo(mutableSetOf(), PhotoAsset::id)
                        val discovered = mediaSource
                            .queryMediaStore(MediaStoreQuery(access, discoveryCursor))
                            .filterNot { photo -> photo.id in knownPhotoIds }
                        val merged = mergeWithStoredPhotos(discovered)
                        if (merged.isNotEmpty()) {
                            // DATE_ADDED rows can become visible out of order, so keep the
                            // discovery floor stable instead of advancing past late rows.
                            repository.upsertPhotos(merged)
                        }
                        mediaSource.queryMediaStore(MediaStoreQuery(access, null))
                            .mapTo(mutableSetOf(), PhotoAsset::id)
                    }

                    PhotoLibraryAccess.Partial -> {
                        val selected = mergeWithStoredPhotos(
                            mediaSource.queryMediaStore(MediaStoreQuery(access, null)),
                        )
                        repository.upsertPhotos(selected)
                        selected.mapTo(mutableSetOf(), PhotoAsset::id)
                    }

                    PhotoLibraryAccess.Denied -> emptySet()
                }
                reconcileAccess(
                    access = access,
                    visibleIds = visibleIds,
                )
                completedInitialSync.set(true)
                mutableStatus.value = MediaLibraryStatus.Ready
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Throwable) {
                mutableStatus.value = MediaLibraryStatus.Failed(error)
                throw error
            }
            }
        }
        if (notifyCompletion) mutableSyncCompletions.emit(Unit)
    }

    suspend fun importPickerUris(contentUris: List<String>): PickerImportResult =
        withContext(ioDispatcher) {
            val result = withExclusive {
                operationMutex.withLock {
                if (contentUris.isEmpty()) return@withLock PickerImportResult(0, emptyList())
                val resolvedPhotos = mutableListOf<PhotoAsset>()
                var importedCount = 0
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
                        mergeWithStoredPhoto(resolved).also { merged ->
                            resolvedPhotos += merged
                            if (persisted) {
                                importedCount += 1
                            } else {
                                failures += PickerImportFailure(
                                    contentUri,
                                    PickerPermissionNotPersistedException(contentUri),
                                )
                            }
                        }
                    }
                        .onFailure { error -> failures += PickerImportFailure(contentUri, error) }
                }
                repository.upsertPhotos(resolvedPhotos)
                PickerImportResult(importedCount, failures)
                }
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

    override suspend fun resetWithNewBaseline(reset: suspend (SyncCursor) -> Unit) =
        withContext(ioDispatcher) {
            operationMutex.withLock {
                val cursor = currentBaselineCursor()
                reset(cursor)
                completedInitialSync.set(true)
                mutableStatus.value = MediaLibraryStatus.Ready
            }
        }

    private suspend fun <T> withExclusive(block: suspend () -> T): T {
        val lock = exclusiveLock
        return if (lock == null) block() else lock.withLock(block)
    }

    private suspend fun currentBaselineCursor(): SyncCursor {
        val access = mediaSource.currentAccess()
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
        return SyncCursor(baselineTimestamp, idsAtBaseline)
    }

    private suspend fun establishBaseline(access: PhotoLibraryAccess): SyncCursor {
        val cursor = currentBaselineCursor()
        repository.initializeSyncCursor(cursor)
        return repository.snapshot().syncCursor ?: cursor
    }

    private suspend fun mergeWithStoredPhotos(photos: List<PhotoAsset>): List<PhotoAsset> =
        photos.map { mergeWithStoredPhoto(it) }

    private suspend fun recoverLocalPickerMediaStoreIdentities(
        photos: List<PhotoAsset>,
    ): List<PhotoAsset> = buildList {
        photos.forEach { photo ->
            val needsIdentityRecovery =
                photo.origin == PhotoOrigin.PhotoPicker &&
                    photo.availability == PhotoAvailability.Available &&
                    !photo.hasMediaStoreIdentity() &&
                    PickerAssetResolver.isLocalPickerUri(photo.contentUri)
            if (!needsIdentityRecovery) return@forEach

            val resolved = mediaSource.resolvePickerUri(photo.contentUri)
            if (resolved.hasMediaStoreIdentity()) {
                add(mergeWithStoredPhoto(resolved))
            }
        }
    }

    private suspend fun mergeWithStoredPhoto(photo: PhotoAsset): PhotoAsset {
        val mediaStoreVolume = photo.mediaStoreVolume
        val mediaStoreId = photo.mediaStoreId
        val identityOwner = if (mediaStoreVolume != null && mediaStoreId != null) {
            repository.findByMediaStoreIdentity(mediaStoreVolume, mediaStoreId)
        } else {
            null
        }
        val contentOwner = repository.findByContentUri(photo.contentUri)
        val stored = identityOwner ?: contentOwner ?: return photo
        val storedPicker = contentOwner?.takeIf { owner ->
            owner.origin == PhotoOrigin.PhotoPicker
        }
        val storedAnalysis = storedPicker ?: stored

        val failedPickerCannotReplaceAvailableSource =
            photo.origin == PhotoOrigin.PhotoPicker &&
                photo.availability == PhotoAvailability.PersistGrantFailed &&
                stored.origin != PhotoOrigin.PhotoPicker &&
                stored.availability == PhotoAvailability.Available
        if (failedPickerCannotReplaceAvailableSource) return stored

        val preservePickerGrant = stored.origin == PhotoOrigin.PhotoPicker &&
            photo.origin != PhotoOrigin.PhotoPicker
        return photo.copy(
            id = stored.id,
            contentUri = if (preservePickerGrant) stored.contentUri else photo.contentUri,
            origin = if (preservePickerGrant) stored.origin else photo.origin,
            displayName = photo.displayName ?: storedPicker?.displayName ?: stored.displayName,
            mimeType = photo.mimeType ?: storedPicker?.mimeType ?: stored.mimeType,
            width = photo.width ?: storedPicker?.width ?: stored.width,
            height = photo.height ?: storedPicker?.height ?: stored.height,
            sizeBytes = photo.sizeBytes ?: storedPicker?.sizeBytes ?: stored.sizeBytes,
            dateAddedMillis = if (photo.origin == PhotoOrigin.PhotoPicker) {
                stored.dateAddedMillis
            } else {
                photo.dateAddedMillis
            },
            dateModifiedMillis = photo.dateModifiedMillis ?: storedPicker?.dateModifiedMillis
                ?: stored.dateModifiedMillis,
            processingState = storedAnalysis.processingState,
            availability = if (preservePickerGrant &&
                stored.availability == PhotoAvailability.PersistGrantFailed
            ) {
                stored.availability
            } else {
                photo.availability
            },
            analysisRunId = storedAnalysis.analysisRunId,
        )
    }

    private suspend fun reconcileAccess(
        access: PhotoLibraryAccess,
        visibleIds: Set<String>,
    ) {
        val updates = buildMap {
            repository.snapshot().photos.forEach { photo ->
                val availability = when {
                    photo.origin == PhotoOrigin.PhotoPicker -> photo.availability
                    access == PhotoLibraryAccess.Denied -> PhotoAvailability.PermissionRevoked
                    access == PhotoLibraryAccess.Partial && photo.id !in visibleIds ->
                        PhotoAvailability.PermissionRevoked

                    access == PhotoLibraryAccess.Full && photo.id !in visibleIds ->
                        PhotoAvailability.Missing

                    else -> PhotoAvailability.Available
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

private fun SyncCursor.stableDiscoveryCursor(storedPhotos: List<PhotoAsset>): SyncCursor {
    val mediaStorePhotos = storedPhotos.filter { photo -> photo.origin == PhotoOrigin.MediaStore }
    if (mediaStorePhotos.isEmpty()) return this

    val earliestTrackedTimestamp = mediaStorePhotos.minOf(PhotoAsset::dateAddedMillis)
    val trackedIdsAtCursor = mediaStorePhotos
        .asSequence()
        .filter { photo -> photo.dateAddedMillis == timestampMillis }
        .map(PhotoAsset::id)
        .toSet()
    val legacyCursorAdvanced = earliestTrackedTimestamp < timestampMillis ||
        processedIdsAtTimestamp.any { photoId -> photoId in trackedIdsAtCursor }
    if (!legacyCursorAdvanced) return this

    // Older installs advanced this cursor. Reconstruct a floor just before their first
    // tracked batch so rows hidden while that batch was published can be recovered.
    val recoveryTimestamp = minOf(timestampMillis, earliestTrackedTimestamp) -
        LEGACY_CURSOR_RECOVERY_MILLIS
    return SyncCursor(
        timestampMillis = recoveryTimestamp.coerceAtLeast(0L),
        processedIdsAtTimestamp = emptySet(),
    )
}

private const val LEGACY_CURSOR_RECOVERY_MILLIS = 60_000L
