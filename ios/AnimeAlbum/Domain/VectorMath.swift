import Accelerate
import Foundation

enum VectorMath {
    static func l2Norm(_ vector: [Float]) -> Float {
        guard !vector.isEmpty else { return 0 }
        var sumOfSquares: Float = 0
        vDSP_svesq(
            vector,
            1,
            &sumOfSquares,
            vDSP_Length(vector.count)
        )
        return sqrt(sumOfSquares)
    }

    static func normalized(_ vector: [Float]) -> [Float] {
        let norm = l2Norm(vector)
        guard norm > .ulpOfOne else { return vector }
        var divisor = norm
        var result = [Float](repeating: 0, count: vector.count)
        vDSP_vsdiv(
            vector,
            1,
            &divisor,
            &result,
            1,
            vDSP_Length(vector.count)
        )
        return result
    }

    static func cosineDistance(_ lhs: [Float], _ rhs: [Float]) -> Float {
        precondition(lhs.count == rhs.count)
        guard !lhs.isEmpty else { return 1 }
        var dot: Float = 0
        vDSP_dotpr(
            lhs,
            1,
            rhs,
            1,
            &dot,
            vDSP_Length(lhs.count)
        )
        let denominator = l2Norm(lhs) * l2Norm(rhs)
        guard denominator > .ulpOfOne else { return 1 }
        return 1 - dot / denominator
    }

    /// The official CCIP metrics graph maps cosine similarity to [0, 1]
    /// with `(1 - similarity) / 2`.
    static func ccipDistance(_ lhs: [Float], _ rhs: [Float]) -> Float {
        min(1, max(0, cosineDistance(lhs, rhs) / 2))
    }

    static func ccipMatchPercentage(for distance: Float) -> Int {
        Int(((1 - distance) * 100).rounded())
    }

    static func ccipMatchPercentage(forSimilarity similarity: Float) -> Int {
        ccipMatchPercentage(for: 1 - similarity)
    }

    static func mergeCCIP(_ embeddings: [[Float]]) -> [Float] {
        guard let first = embeddings.first else { return [] }
        let lengths = embeddings.map(l2Norm)
        var meanDirection = [Float](repeating: 0, count: first.count)
        for (embedding, length) in zip(embeddings, lengths) where length > .ulpOfOne {
            var divisor = length
            var direction = [Float](repeating: 0, count: embedding.count)
            vDSP_vsdiv(
                embedding,
                1,
                &divisor,
                &direction,
                1,
                vDSP_Length(embedding.count)
            )
            vDSP_vadd(
                meanDirection,
                1,
                direction,
                1,
                &meanDirection,
                1,
                vDSP_Length(meanDirection.count)
            )
        }
        let divisor = Float(embeddings.count)
        var meanDivisor = divisor
        vDSP_vsdiv(
            meanDirection,
            1,
            &meanDivisor,
            &meanDirection,
            1,
            vDSP_Length(meanDirection.count)
        )
        let directionNorm = l2Norm(meanDirection)
        guard directionNorm > .ulpOfOne else { return first }
        let meanLength = lengths.reduce(0, +) / divisor
        var scale = meanLength / directionNorm
        var merged = [Float](repeating: 0, count: meanDirection.count)
        vDSP_vsmul(
            meanDirection,
            1,
            &scale,
            &merged,
            1,
            vDSP_Length(meanDirection.count)
        )
        return merged
    }

    static func medoidIndex(
        in indices: [Int],
        distances: DistanceMatrix
    ) -> Int {
        precondition(!indices.isEmpty)
        let distanceSums = Dictionary(uniqueKeysWithValues: indices.map { row in
            (row, indices.reduce(Float.zero) { $0 + distances[row, $1] })
        })
        return indices.min {
            distanceSums[$0, default: .infinity]
                < distanceSums[$1, default: .infinity]
        }!
    }

    static func medoidIndex(
        in indices: [Int],
        distances: [[Float]]
    ) -> Int {
        medoidIndex(in: indices, distances: DistanceMatrix(distances))
    }
}
