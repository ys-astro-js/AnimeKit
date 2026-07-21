import CoreGraphics
import CoreML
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

    func testUnresolvedClusteringOnlyUsesUnassignedCompleteEmbeddings() {
        let unresolvedID = UUID()
        let heads = [
            HeadDetection(
                id: unresolvedID,
                assetIdentifier: "unresolved",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: nil
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "registered",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: 1
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "incomplete",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [],
                characterID: nil
            ),
        ]

        let candidates = UnresolvedClustering.candidates(in: heads)

        XCTAssertEqual(candidates.map(\.id), [unresolvedID])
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

    func testTensorRendererCreatesOpaqueBackgroundWithoutDrawing() throws {
        let rendered = try ImageTensorFactory.renderRGBA(width: 1, height: 1, background: 114) { _ in }

        XCTAssertEqual(rendered, [114, 114, 114, 255])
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

    func testYOLOTensorConversionKeepsRGBAChannelOrder() throws {
        let rgba: [UInt8] = [
            255, 128, 0, 255,
            0, 64, 255, 255,
        ]

        let tensor = try ImageTensorFactory.yoloNCHW(rgba: rgba, width: 2, height: 1)

        XCTAssertEqual(tensor[0], 1, accuracy: 0.000_001)
        XCTAssertEqual(tensor[1], 0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[2], 128.0 / 255.0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[3], 64.0 / 255.0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[4], 0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[5], 1, accuracy: 0.000_001)
    }

    func testCCIPTensorConversionMatchesChannelNormalization() throws {
        let rgba: [UInt8] = [255, 128, 0, 255]
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]

        let tensor = try ImageTensorFactory.ccipNCHW(rgba: rgba, width: 1, height: 1)

        XCTAssertEqual(tensor[0], (1 - mean[0]) / standardDeviation[0], accuracy: 0.000_001)
        XCTAssertEqual(tensor[1], (128.0 / 255.0 - mean[1]) / standardDeviation[1], accuracy: 0.000_001)
        XCTAssertEqual(tensor[2], -mean[2] / standardDeviation[2], accuracy: 0.000_001)
    }

    func testDirectTensorWritesMatchArrayPreprocessing() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 6, height: 4))
        let image = renderer.image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3, height: 4))
            UIColor.cyan.setFill()
            context.fill(CGRect(x: 3, y: 0, width: 3, height: 4))
        }

        let expectedYOLO = try ImageTensorFactory.yoloTensor(image: image, size: 8)
        var directYOLO = [Float](repeating: 0, count: 3 * 8 * 8)
        let directTransform = try directYOLO.withUnsafeMutableBufferPointer { buffer in
            try ImageTensorFactory.yoloTensor(
                image: image,
                size: 8,
                into: buffer.baseAddress!
            )
        }
        XCTAssertEqual(directYOLO, expectedYOLO.tensor)
        XCTAssertEqual(directTransform.scale, expectedYOLO.transform.scale)
        XCTAssertEqual(directTransform.padX, expectedYOLO.transform.padX)
        XCTAssertEqual(directTransform.padY, expectedYOLO.transform.padY)

        let box = NormalizedBox(minX: 0.2, minY: 0, maxX: 0.8, maxY: 1)
        let expectedCCIP = try ImageTensorFactory.ccipTensor(
            image: image,
            normalizedBox: box,
            size: 4
        )
        var directCCIP = [Float](repeating: 0, count: 3 * 4 * 4)
        try directCCIP.withUnsafeMutableBufferPointer { buffer in
            try ImageTensorFactory.ccipTensor(
                image: image,
                normalizedBox: box,
                size: 4,
                into: buffer.baseAddress!
            )
        }
        XCTAssertEqual(directCCIP, expectedCCIP)
    }

    func testBenchmarkMeasurementCalculatesOperationsPerSecond() {
        let measurement = BenchmarkMeasurement(
            stage: .embedding,
            elapsedSeconds: 2.5,
            operationCount: 10
        )

        XCTAssertEqual(measurement.operationsPerSecond, 4, accuracy: 0.0001)
    }

    func testBenchmarkProgressUsesCurrentWorkCount() {
        let progress = BenchmarkProgress(completed: 4, total: 10)

        XCTAssertEqual(progress.fraction, 0.4, accuracy: 0.0001)
    }

    func testBenchmarkReportCalculatesImageThroughput() {
        let report = BenchmarkReport(
            imageCount: 24,
            detectionCount: 30,
            clusterCount: 3,
            computeUnits: BenchmarkComputeUnitReport(
                detector: "CPU+Neural Engine",
                embedding: "CPU+GPU"
            ),
            totalElapsedSeconds: 6,
            measurements: [],
            resourceUsage: BenchmarkResourceUsage(
                averageCPUPercentage: nil,
                peakCPUPercentage: nil,
                initialResidentMemoryBytes: nil,
                peakResidentMemoryBytes: nil,
                finalResidentMemoryBytes: nil,
                initialMetalAllocatedBytes: nil,
                peakMetalAllocatedBytes: nil,
                finalMetalAllocatedBytes: nil
            )
        )

        XCTAssertEqual(report.imagesPerSecond, 4, accuracy: 0.0001)
    }

    func testBenchmarkReportKeepsWallTimeSeparateFromMeasuredStages() {
        let report = BenchmarkReport(
            imageCount: 8,
            detectionCount: 8,
            clusterCount: 2,
            computeUnits: BenchmarkComputeUnitReport(
                detector: "CPU+Neural Engine",
                embedding: "CPU+GPU"
            ),
            totalElapsedSeconds: 10,
            measurements: [
                BenchmarkMeasurement(
                    stage: .detectionPreprocessing,
                    elapsedSeconds: 2,
                    operationCount: 8
                ),
                BenchmarkMeasurement(
                    stage: .detection,
                    elapsedSeconds: 3,
                    operationCount: 8
                ),
            ],
            resourceUsage: BenchmarkResourceUsage(
                averageCPUPercentage: nil,
                peakCPUPercentage: nil,
                initialResidentMemoryBytes: nil,
                peakResidentMemoryBytes: nil,
                finalResidentMemoryBytes: nil,
                initialMetalAllocatedBytes: nil,
                peakMetalAllocatedBytes: nil,
                finalMetalAllocatedBytes: nil
            )
        )

        XCTAssertEqual(report.measuredStageSeconds, 5, accuracy: 0.0001)
        XCTAssertEqual(report.imagesPerSecond, 0.8, accuracy: 0.0001)
    }

    func testCoreMLArrayConversionHonorsPaddedStrides() throws {
        let storage = UnsafeMutablePointer<Float>.allocate(capacity: 6)
        storage.initialize(repeating: -99, count: 6)
        storage[0] = 1
        storage[1] = 2
        storage[4] = 3
        storage[5] = 4
        let array = try MLMultiArray(
            dataPointer: storage,
            shape: [1, 1, 2, 2],
            dataType: .float32,
            strides: [8, 8, 4, 1],
            deallocator: { pointer in pointer.deallocate() }
        )

        XCTAssertEqual(CoreMLInferenceEngine.floatArray(array), [1, 2, 3, 4])
    }
}
