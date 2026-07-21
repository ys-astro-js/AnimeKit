import Foundation

struct YOLOPrediction: Equatable, Sendable {
    var centerX: Float
    var centerY: Float
    var width: Float
    var height: Float
    var confidence: Float
    var corners: (Float, Float, Float, Float) {
        (centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2)
    }
}

enum YOLOPostprocessor {
    static func nonMaximumSuppression(
        _ predictions: [YOLOPrediction],
        confidenceThreshold: Float = AppConstants.detectorConfidence,
        iouThreshold: Float = AppConstants.detectorIoU
    ) -> [YOLOPrediction] {
        let remaining = predictions.filter { $0.confidence >= confidenceThreshold && $0.width > 0 && $0.height > 0 }
            .sorted { $0.confidence > $1.confidence }
        var selected: [YOLOPrediction] = []
        var suppressed = [Bool](repeating: false, count: remaining.count)
        for index in remaining.indices where !suppressed[index] {
            let best = remaining[index]
            selected.append(best)
            guard index + 1 < remaining.count else { continue }
            for candidateIndex in (index + 1)..<remaining.count
            where !suppressed[candidateIndex]
                && intersectionOverUnion(best, remaining[candidateIndex]) > iouThreshold {
                suppressed[candidateIndex] = true
            }
        }
        return selected
    }

    static func intersectionOverUnion(_ lhs: YOLOPrediction, _ rhs: YOLOPrediction) -> Float {
        let a = lhs.corners, b = rhs.corners
        let width = max(0, min(a.2, b.2) - max(a.0, b.0))
        let height = max(0, min(a.3, b.3) - max(a.1, b.1))
        let intersection = width * height
        let union = lhs.width * lhs.height + rhs.width * rhs.height - intersection
        return union > 0 ? intersection / union : 0
    }
}
