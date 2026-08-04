package com.stratocanvas.animekit.core.ml

import kotlin.math.max
import kotlin.math.min

internal data class YoloPrediction(
    val centerX: Float,
    val centerY: Float,
    val width: Float,
    val height: Float,
    val confidence: Float,
) {
    val minX: Float get() = centerX - width / 2f
    val minY: Float get() = centerY - height / 2f
    val maxX: Float get() = centerX + width / 2f
    val maxY: Float get() = centerY + height / 2f
}

internal object YoloPostprocessor {
    fun decode(
        values: FloatArray,
        shape: LongArray,
        transform: LetterboxTransform,
    ): List<YoloPrediction> {
        if (shape.size != 3 || shape[0] != 1L) {
            throw InvalidModelOutputException("Unexpected detector shape: ${shape.contentToString()}")
        }
        val channelFirst = when {
            shape[1] == 5L -> true
            shape[2] == 5L -> false
            else -> throw InvalidModelOutputException(
                "Detector output does not contain five channels: ${shape.contentToString()}",
            )
        }
        val anchors = (if (channelFirst) shape[2] else shape[1]).toInt()
        if (values.size != anchors * 5 || values.any { !it.isFinite() }) {
            throw InvalidModelOutputException("Detector output values are invalid")
        }
        fun value(anchor: Int, channel: Int): Float = if (channelFirst) {
            values[channel * anchors + anchor]
        } else {
            values[anchor * 5 + channel]
        }
        return buildList {
            for (anchor in 0 until anchors) {
                val confidence = value(anchor, 4)
                if (confidence >= MlContract.DETECTOR_CONFIDENCE) {
                    add(
                        YoloPrediction(
                            centerX = (value(anchor, 0) - transform.padX) / transform.scale,
                            centerY = (value(anchor, 1) - transform.padY) / transform.scale,
                            width = value(anchor, 2) / transform.scale,
                            height = value(anchor, 3) / transform.scale,
                            confidence = confidence,
                        ),
                    )
                }
            }
        }
    }

    fun nonMaximumSuppression(
        predictions: List<YoloPrediction>,
        confidenceThreshold: Float = MlContract.DETECTOR_CONFIDENCE,
        iouThreshold: Float = MlContract.DETECTOR_IOU,
    ): List<YoloPrediction> {
        require(confidenceThreshold.isFinite() && iouThreshold.isFinite())
        val remaining = predictions
            .filter {
                it.confidence.isFinite() && it.confidence >= confidenceThreshold &&
                    it.width.isFinite() && it.width > 0f && it.height.isFinite() && it.height > 0f
            }
            .sortedByDescending(YoloPrediction::confidence)
        val suppressed = BooleanArray(remaining.size)
        return buildList {
            for (index in remaining.indices) {
                if (suppressed[index]) continue
                val best = remaining[index]
                add(best)
                for (candidateIndex in index + 1 until remaining.size) {
                    if (!suppressed[candidateIndex] && intersectionOverUnion(best, remaining[candidateIndex]) > iouThreshold) {
                        suppressed[candidateIndex] = true
                    }
                }
            }
        }
    }

    fun intersectionOverUnion(lhs: YoloPrediction, rhs: YoloPrediction): Float {
        val width = max(0f, min(lhs.maxX, rhs.maxX) - max(lhs.minX, rhs.minX))
        val height = max(0f, min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY))
        val intersection = width * height
        val union = lhs.width * lhs.height + rhs.width * rhs.height - intersection
        return if (union > 0f) intersection / union else 0f
    }
}
