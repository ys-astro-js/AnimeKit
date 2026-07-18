import XCTest
@testable import AnimeAlbum

final class YOLOPostprocessorTests: XCTestCase {
    func testNMSRemovesLowerConfidenceOverlap() {
        let first = YOLOPrediction(centerX: 50, centerY: 50, width: 40, height: 40, confidence: 0.9)
        let overlap = YOLOPrediction(centerX: 51, centerY: 51, width: 40, height: 40, confidence: 0.8)
        let separate = YOLOPrediction(centerX: 150, centerY: 150, width: 20, height: 20, confidence: 0.7)
        let result = YOLOPostprocessor.nonMaximumSuppression([overlap, separate, first], iouThreshold: 0.5)
        XCTAssertEqual(result, [first, separate])
    }

    func testConfidenceThreshold() {
        let weak = YOLOPrediction(centerX: 0, centerY: 0, width: 10, height: 10, confidence: 0.2)
        XCTAssertTrue(YOLOPostprocessor.nonMaximumSuppression([weak]).isEmpty)
    }
}

