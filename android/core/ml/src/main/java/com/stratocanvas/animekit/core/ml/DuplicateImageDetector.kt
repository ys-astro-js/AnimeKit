package com.stratocanvas.animekit.core.ml

import kotlin.math.roundToInt

data class PdqPhotoHash(
    val imageId: String,
    val hash: PdqHash,
    val quality: Int,
)

data class DuplicateHashGroup(
    val imageIds: List<String>,
    val minimumSimilarity: Float,
) {
    val id: String = imageIds.joinToString("|")
    val minimumMatchPercentage: Int = (minimumSimilarity * 100f).roundToInt()
}

data class DuplicateImageAsset(
    val imageId: String,
    val pixelWidth: Int,
    val pixelHeight: Int,
    val creationTimeMillis: Long?,
) {
    val pixelCount: Long = pixelWidth.toLong() * pixelHeight
}

object DuplicateImageDetector {
    const val MAXIMUM_HAMMING_DISTANCE = 31
    const val MINIMUM_QUALITY = 50

    fun groups(
        photoHashes: List<PdqPhotoHash>,
        maximumHammingDistance: Int = MAXIMUM_HAMMING_DISTANCE,
        minimumQuality: Int = MINIMUM_QUALITY,
    ): List<DuplicateHashGroup> {
        require(maximumHammingDistance in 0..PdqHash.BIT_COUNT)
        val photos = photoHashes.filter { it.quality >= minimumQuality }.sortedBy(PdqPhotoHash::imageId)
        val clusters = mutableListOf<MutableList<PdqPhotoHash>>()

        photos.forEach { photo ->
            val matchingCluster = clusters.indices.mapNotNull { index ->
                val distances = clusters[index].map { photo.hash.hammingDistance(it.hash) }
                if (distances.all { it <= maximumHammingDistance }) {
                    index to distances.average()
                } else {
                    null
                }
            }.minWithOrNull(compareBy<Pair<Int, Double>> { it.second }.thenBy { it.first })?.first

            if (matchingCluster == null) clusters += mutableListOf(photo)
            else clusters[matchingCluster] += photo
        }

        return clusters.mapNotNull { cluster ->
            if (cluster.size < 2) return@mapNotNull null
            val maximumDistance = cluster.indices.maxOf { lhs ->
                (lhs + 1 until cluster.size).maxOfOrNull { rhs ->
                    cluster[lhs].hash.hammingDistance(cluster[rhs].hash)
                } ?: 0
            }
            DuplicateHashGroup(
                imageIds = cluster.map(PdqPhotoHash::imageId),
                minimumSimilarity = 1f - maximumDistance.toFloat() / PdqHash.BIT_COUNT,
            )
        }.sortedWith(
            compareByDescending<DuplicateHashGroup> { it.imageIds.size }.thenBy(DuplicateHashGroup::id),
        )
    }

    fun recommendedKeeper(assets: List<DuplicateImageAsset>): String? = assets.maxWithOrNull(
        compareBy<DuplicateImageAsset> { it.pixelCount }
            .thenComparator { lhs, rhs ->
                when {
                    lhs.creationTimeMillis == null && rhs.creationTimeMillis != null -> -1
                    lhs.creationTimeMillis != null && rhs.creationTimeMillis == null -> 1
                    lhs.creationTimeMillis != null && rhs.creationTimeMillis != null ->
                        rhs.creationTimeMillis.compareTo(lhs.creationTimeMillis)
                    else -> 0
                }
            }
            .thenComparator { lhs, rhs -> rhs.imageId.compareTo(lhs.imageId) },
    )?.imageId
}
