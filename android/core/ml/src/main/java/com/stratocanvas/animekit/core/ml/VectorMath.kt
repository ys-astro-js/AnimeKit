package com.stratocanvas.animekit.core.ml

import kotlin.math.roundToInt
import kotlin.math.sqrt

class DistanceMatrix(
    val dimension: Int,
    values: FloatArray,
) {
    private val values = values.copyOf()

    init {
        require(dimension >= 0)
        require(values.size == dimension * dimension)
        require(values.all(Float::isFinite)) { "Distance matrix contains a non-finite value" }
    }

    constructor(rows: List<FloatArray>) : this(
        rows.size,
        rows.also { matrix ->
            require(matrix.all { it.size == matrix.size }) { "Distance matrix must be square" }
        }.flatMap { it.asIterable() }.toFloatArray(),
    )

    operator fun get(row: Int, column: Int): Float {
        require(row in 0 until dimension && column in 0 until dimension)
        return values[row * dimension + column]
    }

    fun row(row: Int): FloatArray {
        require(row in 0 until dimension)
        return values.copyOfRange(row * dimension, (row + 1) * dimension)
    }

    fun toFloatArray(): FloatArray = values.copyOf()
}

object VectorMath {
    fun l2Norm(vector: FloatArray): Float {
        requireFinite(vector)
        var sum = 0.0
        vector.forEach { value -> sum += value.toDouble() * value }
        return sqrt(sum).toFloat()
    }

    fun normalized(vector: FloatArray): FloatArray {
        val norm = l2Norm(vector)
        return if (norm <= Float.MIN_VALUE) vector.copyOf() else FloatArray(vector.size) { vector[it] / norm }
    }

    fun cosineDistance(lhs: FloatArray, rhs: FloatArray): Float {
        requireSameDimensions(lhs, rhs)
        if (lhs.isEmpty()) return 1f
        var dot = 0.0
        for (index in lhs.indices) dot += lhs[index].toDouble() * rhs[index]
        val denominator = l2Norm(lhs) * l2Norm(rhs)
        return if (denominator <= Float.MIN_VALUE) 1f else (1.0 - dot / denominator).toFloat()
    }

    fun ccipDistance(lhs: FloatArray, rhs: FloatArray): Float =
        (cosineDistance(lhs, rhs) / 2f).coerceIn(0f, 1f)

    fun ccipMatchPercentage(distance: Float): Int {
        require(distance.isFinite())
        return ((1f - distance) * 100f).roundToInt()
    }

    fun mergeCcip(embeddings: List<FloatArray>): FloatArray {
        if (embeddings.isEmpty()) return FloatArray(0)
        val dimensions = embeddings.first().size
        require(embeddings.all { it.size == dimensions }) { "Embedding dimensions do not match" }
        embeddings.forEach(::requireFinite)
        val lengths = embeddings.map(::l2Norm)
        val meanDirection = FloatArray(dimensions)
        embeddings.zip(lengths).forEach { (embedding, length) ->
            if (length > Float.MIN_VALUE) {
                for (index in embedding.indices) meanDirection[index] += embedding[index] / length
            }
        }
        for (index in meanDirection.indices) meanDirection[index] /= embeddings.size
        val directionNorm = l2Norm(meanDirection)
        if (directionNorm <= Float.MIN_VALUE) return embeddings.first().copyOf()
        val meanLength = lengths.sum() / embeddings.size
        return FloatArray(dimensions) { meanDirection[it] * meanLength / directionNorm }
    }

    fun medoidIndex(indices: List<Int>, distances: DistanceMatrix): Int {
        require(indices.isNotEmpty())
        require(indices.all { it in 0 until distances.dimension })
        return indices.minWithOrNull(
            compareBy<Int> { row -> indices.sumOf { distances[row, it].toDouble() } }.thenBy { it },
        ) ?: error("Non-empty indices did not produce a medoid")
    }

    private fun requireSameDimensions(lhs: FloatArray, rhs: FloatArray) {
        require(lhs.size == rhs.size) { "Vector dimensions do not match" }
        requireFinite(lhs)
        requireFinite(rhs)
    }

    private fun requireFinite(vector: FloatArray) {
        require(vector.all(Float::isFinite)) { "Vector contains a non-finite value" }
    }
}
