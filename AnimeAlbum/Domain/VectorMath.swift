import Foundation

enum VectorMath {
    static func l2Norm(_ vector: [Float]) -> Float {
        sqrt(vector.reduce(0) { $0 + $1 * $1 })
    }

    static func normalized(_ vector: [Float]) -> [Float] {
        let norm = l2Norm(vector)
        guard norm > .ulpOfOne else { return vector }
        return vector.map { $0 / norm }
    }

    static func cosineDistance(_ lhs: [Float], _ rhs: [Float]) -> Float {
        precondition(lhs.count == rhs.count)
        let dot = zip(lhs, rhs).reduce(Float.zero) { $0 + $1.0 * $1.1 }
        let denominator = l2Norm(lhs) * l2Norm(rhs)
        guard denominator > .ulpOfOne else { return 1 }
        return 1 - dot / denominator
    }

    /// The official CCIP metrics graph maps cosine similarity to [0, 1]
    /// with `(1 - similarity) / 2`.
    static func ccipDistance(_ lhs: [Float], _ rhs: [Float]) -> Float {
        min(1, max(0, cosineDistance(lhs, rhs) / 2))
    }

    static func mergeCCIP(_ embeddings: [[Float]]) -> [Float] {
        guard let first = embeddings.first else { return [] }
        let lengths = embeddings.map(l2Norm)
        var meanDirection = [Float](repeating: 0, count: first.count)
        for (embedding, length) in zip(embeddings, lengths) where length > .ulpOfOne {
            for index in meanDirection.indices { meanDirection[index] += embedding[index] / length }
        }
        let divisor = Float(embeddings.count)
        meanDirection = meanDirection.map { $0 / divisor }
        let directionNorm = l2Norm(meanDirection)
        guard directionNorm > .ulpOfOne else { return first }
        let meanLength = lengths.reduce(0, +) / divisor
        return meanDirection.map { $0 / directionNorm * meanLength }
    }

    static func medoidIndex(in indices: [Int], distances: [[Float]]) -> Int {
        precondition(!indices.isEmpty)
        return indices.min { lhs, rhs in
            indices.reduce(0) { $0 + distances[lhs][$1] } < indices.reduce(0) { $0 + distances[rhs][$1] }
        }!
    }
}
