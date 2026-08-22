package com.stratocanvas.animekit.core.analysis

import com.stratocanvas.animekit.core.domain.DuplicateGroupReplacement
import com.stratocanvas.animekit.core.domain.DuplicatePhotoHash
import com.stratocanvas.animekit.core.domain.DuplicateScanContract
import com.stratocanvas.animekit.core.ml.DuplicateImageAsset
import com.stratocanvas.animekit.core.ml.DuplicateImageDetector
import com.stratocanvas.animekit.core.ml.PdqHash
import com.stratocanvas.animekit.core.ml.PdqPhotoHash

internal object DuplicateGroupPlanner {
    fun plan(hashes: List<DuplicatePhotoHash>): List<DuplicateGroupReplacement> {
        val recordsByPhotoId = hashes.associateBy { record -> record.photo.id }
        return DuplicateImageDetector.groups(
            hashes.map { record ->
                PdqPhotoHash(
                    imageId = record.photo.id,
                    hash = PdqHash(record.fingerprint.words),
                    quality = record.quality,
                )
            },
            maximumHammingDistance = DuplicateScanContract.MAXIMUM_HAMMING_DISTANCE,
            minimumQuality = DuplicateScanContract.MINIMUM_QUALITY,
        ).mapIndexed { index, group ->
            val photos = group.imageIds.map { photoId ->
                requireNotNull(recordsByPhotoId[photoId])
            }
            val keeperId = requireNotNull(
                DuplicateImageDetector.recommendedKeeper(
                    photos.map { record ->
                        DuplicateImageAsset(
                            imageId = record.photo.id,
                            pixelWidth = record.photo.width ?: 0,
                            pixelHeight = record.photo.height ?: 0,
                            creationTimeMillis = record.photo.creationTimeMillis,
                        )
                    },
                ),
            )
            DuplicateGroupReplacement(
                id = group.id,
                photoIds = group.imageIds,
                recommendedKeeperId = keeperId,
                minimumSimilarity = group.minimumSimilarity,
                groupingVersion = DuplicateScanContract.PERSISTENCE_VERSION,
                groupPosition = index,
            )
        }
    }
}
