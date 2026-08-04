import XCTest
@testable import AnimeKit

@MainActor
final class OPTICSClusteringTests: XCTestCase {
    func testSeparatesTwoDenseGroupsAndNoise() async throws {
        let service = OPTICSClusteringService(maxEpsilon: 0.2, minimumSamples: 2)
        let distances: [[Float]] = [
            [0, 0.1, 0.8, 0.9, 0.9],
            [0.1, 0, 0.85, 0.9, 0.9],
            [0.8, 0.85, 0, 0.1, 0.9],
            [0.9, 0.9, 0.1, 0, 0.9],
            [0.9, 0.9, 0.9, 0.9, 0]
        ]
        let labels = await service.opticsLabels(
            distances: DistanceMatrix(distances)
        )
        XCTAssertEqual(labels[0], labels[1])
        XCTAssertEqual(labels[2], labels[3])
        XCTAssertNotEqual(labels[0], labels[2])
        XCTAssertEqual(labels[4], -1)
    }

    func testNoiseBecomesSingletonUnresolvedCluster() async throws {
        let service = OPTICSClusteringService(maxEpsilon: 0.2, minimumSamples: 2)
        let heads = (0..<2).map { index in
            HeadDetection(
                id: UUID(), assetIdentifier: "\(index)",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1, embedding: [Float(index), 1]
            )
        }
        let result = try await service.cluster(
            heads: heads,
            distances: DistanceMatrix([[0, 1], [1, 0]])
        )
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { $0.headIDs.count == 1 })
    }
}
