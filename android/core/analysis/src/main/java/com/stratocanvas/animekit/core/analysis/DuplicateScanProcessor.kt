package com.stratocanvas.animekit.core.analysis

import android.graphics.Bitmap
import com.stratocanvas.animekit.core.domain.DuplicateFingerprint
import com.stratocanvas.animekit.core.domain.DuplicateHashRecord
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.domain.DuplicateScanRepository
import com.stratocanvas.animekit.core.domain.PhotoAsset
import com.stratocanvas.animekit.core.ml.PdqHasher
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

fun interface DuplicatePhotoHashComputer {
    suspend fun compute(photo: PhotoAsset): DuplicateHashRecord
}

class DuplicateScanProcessor(
    private val repository: DuplicateScanRepository,
    private val hashComputer: DuplicatePhotoHashComputer,
    private val dispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val maxConcurrency: Int = DuplicateScanContract.MAX_CONCURRENT_HASHES,
    private val checkpointSize: Int = DuplicateScanContract.HASH_CHECKPOINT_SIZE,
) {
    constructor(
        repository: DuplicateScanRepository,
        imageDecoder: AnalysisImageDecoder,
        hasher: PhotoDuplicateHasher = PhotoDuplicateHasher(PdqHasher::hash),
        dispatcher: CoroutineDispatcher = Dispatchers.Default,
        maxConcurrency: Int = DuplicateScanContract.MAX_CONCURRENT_HASHES,
        checkpointSize: Int = DuplicateScanContract.HASH_CHECKPOINT_SIZE,
    ) : this(
        repository = repository,
        hashComputer = ImageDuplicatePhotoHashComputer(imageDecoder, hasher, dispatcher),
        dispatcher = dispatcher,
        maxConcurrency = maxConcurrency,
        checkpointSize = checkpointSize,
    )

    suspend fun process(): DuplicateScanOutcome {
        val candidates = repository.duplicateScanCandidates()
            .distinctBy(PhotoAsset::id)
            .sortedBy(PhotoAsset::id)
        repository.beginDuplicateScan(candidates.size)
        if (candidates.isEmpty()) {
            repository.replaceDuplicateGroups(emptyList())
            repository.completeDuplicateScan()
            return DuplicateScanOutcome.Completed
        }
        return try {
            val stored = repository.validStoredHashes(candidates.map(PhotoAsset::id))
                .associateBy { record -> record.photo.id }
            val pending = mutableListOf<DuplicateHashRecord>()
            var completed = stored.size
            repository.checkpointDuplicateScanProgress(completed, candidates.size)
            val identifiersNeedingHash = candidates.filter { photo -> photo.id !in stored }
            val semaphore = Semaphore(maxConcurrency)
            coroutineScope {
                identifiersNeedingHash.chunked(maxConcurrency).forEach { batch ->
                    val hashed = batch.map { photo ->
                        async(dispatcher) {
                            semaphore.withPermit { hashComputer.compute(photo) }
                        }
                    }.awaitAll()
                    pending += hashed
                    completed += hashed.size
                    if (pending.size >= checkpointSize) {
                        repository.saveDuplicateHashes(pending.toList())
                        pending.clear()
                    }
                    repository.checkpointDuplicateScanProgress(completed, candidates.size)
                }
            }
            if (pending.isNotEmpty()) {
                repository.saveDuplicateHashes(pending)
            }
            val hashes = repository.validStoredHashes(candidates.map(PhotoAsset::id))
            if (hashes.size != candidates.size) {
                repository.failDuplicateScan()
                return DuplicateScanOutcome.Failed("Incomplete duplicate hashes")
            }
            repository.replaceDuplicateGroups(DuplicateGroupPlanner.plan(hashes))
            repository.completeDuplicateScan()
            DuplicateScanOutcome.Completed
        } catch (cancellation: CancellationException) {
            repository.cancelDuplicateScan()
            throw cancellation
        } catch (error: Exception) {
            repository.failDuplicateScan()
            DuplicateScanOutcome.Failed(error.message ?: error.javaClass.simpleName)
        } catch (error: LinkageError) {
            repository.failDuplicateScan()
            DuplicateScanOutcome.Failed(error.message ?: error.javaClass.simpleName)
        }
    }
}

sealed interface DuplicateScanOutcome {
    data object Completed : DuplicateScanOutcome
    data class Failed(val message: String) : DuplicateScanOutcome
}

private class ImageDuplicatePhotoHashComputer(
    private val imageDecoder: AnalysisImageDecoder,
    private val hasher: PhotoDuplicateHasher,
    private val dispatcher: CoroutineDispatcher,
) : DuplicatePhotoHashComputer {
    override suspend fun compute(photo: PhotoAsset): DuplicateHashRecord {
        var bitmap: Bitmap? = null
        return try {
            val decoded = imageDecoder.decode(photo.contentUri)
            bitmap = decoded
            val hash = withContext(dispatcher) { hasher.hash(decoded) }
            DuplicateHashRecord(
                photoId = photo.id,
                fingerprint = DuplicateFingerprint.fromWords(hash.hash.words),
                quality = hash.quality,
                hashPipelineVersion = DuplicateScanContract.HASH_PIPELINE_VERSION,
                sourceModifiedMillis = photo.dateModifiedMillis,
            )
        } finally {
            bitmap?.recycle()
        }
    }
}
