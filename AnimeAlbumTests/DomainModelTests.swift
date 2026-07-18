import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

final class DomainModelTests: XCTestCase {
    func testNormalizedBoxPaddingClampsToImage() {
        let box = NormalizedBox(minX: 0.02, minY: 0.02, maxX: 0.5, maxY: 0.5).padded(by: 0.1)
        XCTAssertEqual(box.minX, 0)
        XCTAssertEqual(box.minY, 0)
        XCTAssertGreaterThan(box.maxX, 0.5)
    }

    func testConstantsMatchPinnedModelContract() {
        XCTAssertEqual(AppConstants.embeddingDimensions, 768)
        XCTAssertEqual(AppConstants.detectorConfidence, 0.368)
        XCTAssertEqual(AppConstants.ccipThreshold, 0.1784751, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMaxEpsilon, 0.1836454, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMinimumSamples, 5)
    }

    func testBoundingBoxMappingAccountsForAspectFitLetterboxing() {
        let box = NormalizedBox(minX: 0.25, minY: 0.2, maxX: 0.75, maxY: 0.8)
        let rect = ImageGeometry.displayedRect(
            for: box,
            imageSize: CGSize(width: 200, height: 100),
            containerSize: CGSize(width: 100, height: 100)
        )
        XCTAssertEqual(rect.minX, 25, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 35, accuracy: 0.001)
        XCTAssertEqual(rect.width, 50, accuracy: 0.001)
        XCTAssertEqual(rect.height, 30, accuracy: 0.001)
    }

    func testBoundingBoxMappingPreservesPortraitAspectRatio() {
        let box = NormalizedBox(minX: 0.1, minY: 0.25, maxX: 0.6, maxY: 0.75)
        let rect = ImageGeometry.displayedRect(
            for: box,
            imageSize: CGSize(width: 1_000, height: 2_000),
            containerSize: CGSize(width: 300, height: 200)
        )

        XCTAssertEqual(rect.minX, 110, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 50, accuracy: 0.001)
        XCTAssertEqual(rect.width, 50, accuracy: 0.001)
        XCTAssertEqual(rect.height, 100, accuracy: 0.001)
    }

    func testTensorRendererKeepsTopScanlineAtTop() throws {
        let sourcePixels: [UInt8] = [
            255, 0, 0, 255, 255, 0, 0, 255,
            0, 0, 255, 255, 0, 0, 255, 255,
        ]
        let provider = CGDataProvider(data: Data(sourcePixels) as CFData)!
        let source = CGImage(
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 8,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!

        let rendered = try ImageTensorFactory.renderRGBA(width: 2, height: 2, background: 0) { context in
            context.draw(source, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }

        XCTAssertEqual(Array(rendered[0..<8]), Array(sourcePixels[0..<8]))
        XCTAssertEqual(Array(rendered[8..<16]), Array(sourcePixels[8..<16]))
    }

    func testStagedEmbeddingInputMatchesCombinedPreprocessing() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 8))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 4, y: 0, width: 4, height: 8))
        }
        let box = NormalizedBox(minX: 0.25, minY: 0, maxX: 0.75, maxY: 1)

        let combined = try ImageTensorFactory.ccipTensor(image: image, normalizedBox: box, size: 4)
        let crop = try ImageTensorFactory.croppedImage(image: image, normalizedBox: box)
        let staged = try ImageTensorFactory.ccipTensor(croppedImage: crop, size: 4)

        XCTAssertEqual(staged, combined)
    }

    func testBenchmarkMeasurementCalculatesOperationsPerSecond() {
        let measurement = BenchmarkMeasurement(
            stage: .embedding,
            elapsedSeconds: 2.5,
            operationCount: 10
        )

        XCTAssertEqual(measurement.operationsPerSecond, 4, accuracy: 0.0001)
    }
}
