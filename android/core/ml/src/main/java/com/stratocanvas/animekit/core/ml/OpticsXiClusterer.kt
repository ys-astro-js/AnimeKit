package com.stratocanvas.animekit.core.ml

import java.util.PriorityQueue
import kotlin.math.max

data class ClusterHead(
    val id: String,
    val embedding: FloatArray,
)

data class OpticsClusterResult(
    val id: Int,
    val headIds: List<String>,
    val representativeHeadId: String,
    val mergedEmbedding: FloatArray,
)

class OpticsXiClusterer(
    private val maxEpsilon: Float = MlContract.OPTICS_MAX_EPSILON,
    private val minimumSamples: Int = MlContract.OPTICS_MINIMUM_SAMPLES,
    private val xi: Float = MlContract.OPTICS_XI,
) {
    init {
        require(maxEpsilon.isFinite() && maxEpsilon >= 0f)
        require(minimumSamples > 0)
        require(xi.isFinite() && xi > 0f && xi < 1f)
    }

    fun cluster(heads: List<ClusterHead>, distances: DistanceMatrix): List<OpticsClusterResult> {
        require(heads.size == distances.dimension) { "Head count and distance dimension differ" }
        if (heads.isEmpty()) return emptyList()
        val labels = labels(distances)
        var nextNoiseLabel = (labels.maxOrNull() ?: -1) + 1
        val grouped = linkedMapOf<Int, MutableList<Int>>()
        labels.indices.forEach { index ->
            val label = if (labels[index] < 0) nextNoiseLabel++ else labels[index]
            grouped.getOrPut(label) { mutableListOf() }.add(index)
        }
        return grouped.toSortedMap().values.mapIndexed { resultIndex, indices ->
            val medoid = VectorMath.medoidIndex(indices, distances)
            OpticsClusterResult(
                id = resultIndex,
                headIds = indices.map { heads[it].id },
                representativeHeadId = heads[medoid].id,
                mergedEmbedding = VectorMath.mergeCcip(indices.map { heads[it].embedding }),
            )
        }
    }

    fun labels(distances: DistanceMatrix): IntArray {
        val count = distances.dimension
        if (count < minimumSamples) return IntArray(count) { -1 }
        val processed = BooleanArray(count)
        val reachability = FloatArray(count) { Float.POSITIVE_INFINITY }
        val predecessor = IntArray(count) { -1 }
        val ordering = mutableListOf<Int>()

        fun neighbors(point: Int): List<Int> = (0 until count).filter {
            it != point && distances[point, it] <= maxEpsilon
        }

        fun coreDistance(point: Int, neighbors: List<Int>): Float? {
            val requiredNeighbors = minimumSamples - 1
            if (neighbors.size < requiredNeighbors) return null
            if (requiredNeighbors == 0) return 0f
            return neighbors.map { distances[point, it] }.sorted()[requiredNeighbors - 1]
        }

        fun update(point: Int, neighbors: List<Int>, coreDistance: Float, seeds: PriorityQueue<Seed>) {
            neighbors.filterNot { processed[it] }.forEach { neighbor ->
                val candidate = max(coreDistance, distances[point, neighbor])
                if (candidate < reachability[neighbor]) {
                    reachability[neighbor] = candidate
                    predecessor[neighbor] = point
                    seeds.add(Seed(neighbor, candidate))
                }
            }
        }

        for (start in 0 until count) {
            if (processed[start]) continue
            val firstNeighbors = neighbors(start)
            processed[start] = true
            ordering += start
            val firstCore = coreDistance(start, firstNeighbors) ?: continue
            val seeds = PriorityQueue<Seed>(compareBy<Seed> { it.reachability }.thenBy { it.point })
            update(start, firstNeighbors, firstCore, seeds)
            while (seeds.isNotEmpty()) {
                val candidate = seeds.remove()
                val next = candidate.point
                if (processed[next] || candidate.reachability != reachability[next]) continue
                val nextNeighbors = neighbors(next)
                processed[next] = true
                ordering += next
                coreDistance(next, nextNeighbors)?.let { update(next, nextNeighbors, it, seeds) }
            }
        }

        val orderedReachability = ordering.map { reachability[it] }
        val orderedPredecessor = ordering.map { predecessor[it] }
        return xiLabels(ordering, xiClusters(orderedReachability, orderedPredecessor, ordering))
    }

    private fun xiClusters(
        reachability: List<Float>,
        predecessor: List<Int>,
        ordering: List<Int>,
    ): List<IntRange> {
        val plot = reachability + Float.POSITIVE_INFINITY
        val xiComplement = 1f - xi
        val pointCount = reachability.size
        val steepUp = BooleanArray(pointCount)
        val steepDown = BooleanArray(pointCount)
        val upward = BooleanArray(pointCount)
        val downward = BooleanArray(pointCount)
        for (index in 0 until pointCount) {
            val ratio = plot[index] / plot[index + 1]
            if (ratio.isNaN()) continue
            steepUp[index] = ratio <= xiComplement
            steepDown[index] = ratio >= 1f / xiComplement
            upward[index] = ratio < 1f
            downward[index] = ratio > 1f
        }

        var areas = mutableListOf<SteepDownArea>()
        val clusters = mutableListOf<IntRange>()
        var cursor = 0
        var maximumInBetween = 0f

        fun extendedEnd(steep: BooleanArray, opposite: BooleanArray, start: Int): Int {
            var nonSteepCount = 0
            var index = start
            var end = start
            while (index < steep.size) {
                if (steep[index]) {
                    nonSteepCount = 0
                    end = index
                } else if (!opposite[index]) {
                    nonSteepCount++
                    if (nonSteepCount > minimumSamples) break
                } else {
                    return end
                }
                index++
            }
            return end
        }

        fun filterAreas(maximum: Float) {
            areas = if (maximum.isInfinite()) {
                mutableListOf()
            } else {
                areas.mapNotNull { area ->
                    if (maximum > plot[area.start] * xiComplement) null
                    else area.copy(maximumInBetween = max(area.maximumInBetween, maximum))
                }.toMutableList()
            }
        }

        fun corrected(start: Int, initialEnd: Int): IntRange? {
            var end = initialEnd
            while (start < end) {
                if (plot[start] > plot[end]) return start..end
                val endPredecessor = predecessor[end]
                if ((start until end).any { ordering[it] == endPredecessor }) return start..end
                end--
            }
            return null
        }

        for (steepIndex in (0 until pointCount).filter { steepUp[it] || steepDown[it] }) {
            if (steepIndex < cursor) continue
            maximumInBetween = max(maximumInBetween, plot.subList(cursor, steepIndex + 1).maxOrNull() ?: 0f)
            if (steepDown[steepIndex]) {
                filterAreas(maximumInBetween)
                val end = extendedEnd(steepDown, upward, steepIndex)
                areas += SteepDownArea(steepIndex, end, 0f)
                cursor = end + 1
                maximumInBetween = plot[cursor]
                continue
            }

            filterAreas(maximumInBetween)
            val upwardStart = steepIndex
            val upwardEnd = extendedEnd(steepUp, downward, steepIndex)
            cursor = upwardEnd + 1
            maximumInBetween = plot[cursor]
            val upwardClusters = mutableListOf<IntRange>()
            areas.forEach { area ->
                var clusterStart = area.start
                var clusterEnd = upwardEnd
                val endLevel = plot[clusterEnd + 1]
                if (endLevel * xiComplement < area.maximumInBetween) return@forEach
                val downMaximum = plot[area.start]
                if (downMaximum * xiComplement >= endLevel) {
                    while (clusterStart < area.end && plot[clusterStart + 1] > endLevel) clusterStart++
                } else if (endLevel * xiComplement >= downMaximum) {
                    while (clusterEnd > upwardStart && plot[clusterEnd - 1] > downMaximum) clusterEnd--
                }
                val corrected = corrected(clusterStart, clusterEnd) ?: return@forEach
                if (corrected.count() >= minimumSamples && corrected.first <= area.end && corrected.last >= upwardStart) {
                    upwardClusters += corrected
                }
            }
            clusters += upwardClusters.asReversed()
        }
        return clusters
    }

    private fun xiLabels(ordering: List<Int>, clusters: List<IntRange>): IntArray {
        val orderedLabels = IntArray(ordering.size) { -1 }
        var label = 0
        clusters.forEach { cluster ->
            if (cluster.none { orderedLabels[it] != -1 }) {
                cluster.forEach { orderedLabels[it] = label }
                label++
            }
        }
        return IntArray(ordering.size).also { labels ->
            ordering.indices.forEach { orderedIndex ->
                labels[ordering[orderedIndex]] = orderedLabels[orderedIndex]
            }
        }
    }

    private data class Seed(val point: Int, val reachability: Float)
    private data class SteepDownArea(val start: Int, val end: Int, val maximumInBetween: Float)
}
