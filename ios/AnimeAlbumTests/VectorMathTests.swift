import XCTest
@testable import AnimeKit

final class VectorMathTests: XCTestCase {
    func testEmbeddingMergePreservesAverageMagnitudeAndDirection() {
        let merged = VectorMath.mergedEmbedding([[2, 0], [0, 2]])
        XCTAssertEqual(merged[0], sqrt(2), accuracy: 0.0001)
        XCTAssertEqual(merged[1], sqrt(2), accuracy: 0.0001)
        XCTAssertEqual(VectorMath.l2Norm(merged), 2, accuracy: 0.0001)
    }

    func testCosineDistance() {
        XCTAssertEqual(VectorMath.cosineDistance([1, 0], [1, 0]), 0, accuracy: 0.0001)
        XCTAssertEqual(VectorMath.cosineDistance([1, 0], [0, 1]), 1, accuracy: 0.0001)
    }

    func testEmbeddingDistanceMatchesModelMetricMapping() {
        XCTAssertEqual(VectorMath.embeddingDistance([1, 0], [1, 0]), 0, accuracy: 0.0001)
        XCTAssertEqual(VectorMath.embeddingDistance([1, 0], [0, 1]), 0.5, accuracy: 0.0001)
        XCTAssertEqual(VectorMath.embeddingDistance([1, 0], [-1, 0]), 1, accuracy: 0.0001)
    }

    func testMedoidUsesMinimumTotalDistance() {
        let distances = DistanceMatrix([[0, 1, 4], [1, 0, 2], [4, 2, 0]])
        XCTAssertEqual(VectorMath.medoidIndex(in: [0, 1, 2], distances: distances), 1)
    }
}
