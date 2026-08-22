package com.stratocanvas.animekit.core.domain

import kotlinx.coroutines.flow.Flow

object DuplicateScanContract {
    const val HASH_PIPELINE_VERSION = "android-pdq-rgba512-v1"
    const val GROUPING_VERSION = "pdq-q50-d31-complete-link-v1"
    const val PERSISTENCE_VERSION = "$GROUPING_VERSION|$HASH_PIPELINE_VERSION"
    const val MAXIMUM_HAMMING_DISTANCE = 31
    const val MINIMUM_QUALITY = 50
    const val MAX_CONCURRENT_HASHES = 8
    const val HASH_CHECKPOINT_SIZE = 8
    const val MAX_IMAGE_SIDE_PIXELS = 512
}

sealed interface DuplicateScanState {
    data object Idle : DuplicateScanState
    data class Scanning(val completed: Int, val total: Int) : DuplicateScanState
    data object Ready : DuplicateScanState
    data object Failed : DuplicateScanState
}

data class DuplicateHashRecord(
    val photoId: String,
    val fingerprint: DuplicateFingerprint,
    val quality: Int,
    val hashPipelineVersion: String,
    val sourceModifiedMillis: Long?,
) {
    init {
        require(photoId.isNotBlank()) { "Duplicate hash photo ID must not be blank" }
        require(quality in 0..100) { "PDQ quality must be between 0 and 100" }
        require(hashPipelineVersion.isNotBlank()) { "Hash pipeline version must not be blank" }
    }
}

interface DuplicateScanRepository {
    val scanState: Flow<DuplicateScanState>

    suspend fun duplicateScanCandidates(): List<PhotoAsset>

    suspend fun validStoredHashes(photoIds: List<String>): List<DuplicatePhotoHash>

    suspend fun saveDuplicateHashes(records: List<DuplicateHashRecord>)

    suspend fun replaceDuplicateGroups(groups: List<DuplicateGroupReplacement>)

    suspend fun beginDuplicateScan(total: Int)

    suspend fun checkpointDuplicateScanProgress(completed: Int, total: Int)

    suspend fun completeDuplicateScan()

    suspend fun failDuplicateScan()

    suspend fun cancelDuplicateScan()
}

fun resolveDuplicateGroup(
    groups: List<DuplicateGroupSummary>,
    groupId: String,
    anchorPhotoIds: List<String>,
): DuplicateGroupSummary? {
    groups.firstOrNull { group -> group.id == groupId }?.let { return it }
    val anchors = anchorPhotoIds.toSet()
    return groups
        .map { group -> group to group.orderedPhotos.count { photo -> photo.id in anchors } }
        .filter { (_, overlap) -> overlap >= 2 }
        .maxWithOrNull(
            compareBy<Pair<DuplicateGroupSummary, Int>> { it.second }
                .thenByDescending { groups.indexOf(it.first) },
        )
        ?.first
}

fun photoFormatLabel(mimeType: String?): String = when (mimeType?.lowercase()) {
    "image/jpeg", "image/jpg" -> "JPG"
    "image/png" -> "PNG"
    "image/heic", "image/heif" -> "HEIC"
    "image/webp" -> "WEBP"
    "image/gif" -> "GIF"
    null, "" -> ""
    else -> mimeType.substringAfterLast('/').uppercase()
}
