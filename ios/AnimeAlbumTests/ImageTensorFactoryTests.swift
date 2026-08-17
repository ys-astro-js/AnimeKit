import CoreGraphics
import CoreVideo
import UIKit
import XCTest
@testable import AnimeKit

@MainActor
final class ImageTensorFactoryTests: XCTestCase {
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

    func testBoundingBoxMappingPreservesGeometryBeforeAspectFillClipping() {
        let box = NormalizedBox(
            minX: 0.1,
            minY: 0.2,
            maxX: 0.3,
            maxY: 0.8
        )
        let imageRect = ImageGeometry.scaledRect(
            imageSize: CGSize(width: 200, height: 100),
            containerSize: CGSize(width: 100, height: 100),
            mode: .fill
        )
        let rect = ImageGeometry.displayedRect(for: box, in: imageRect)

        XCTAssertEqual(imageRect.minX, -50, accuracy: 0.001)
        XCTAssertEqual(imageRect.minY, 0, accuracy: 0.001)
        XCTAssertEqual(imageRect.width, 200, accuracy: 0.001)
        XCTAssertEqual(imageRect.height, 100, accuracy: 0.001)
        XCTAssertEqual(rect.minX, -30, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 20, accuracy: 0.001)
        XCTAssertEqual(rect.width, 40, accuracy: 0.001)
        XCTAssertEqual(rect.height, 60, accuracy: 0.001)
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

    func testYOLOPixelBufferKeepsBGRAChannelOrderAndTransform() throws {
        let rgba: [UInt8] = [
            255, 128, 0, 255,
            0, 64, 255, 255,
        ]
        let image = makeRGBAImage(width: 2, height: 1, pixels: rgba)

        let prepared = try ImageTensorFactory.yoloPixelBuffer(image: image, size: 2)
        let bytes = pixelBytes(prepared.pixelBuffer)

        XCTAssertEqual(Array(bytes[0..<8]), [0, 128, 255, 255, 255, 64, 0, 255])
        XCTAssertEqual(prepared.transform.scale, 1)
        XCTAssertEqual(prepared.transform.padX, 0)
        XCTAssertEqual(prepared.transform.padY, 0)
        XCTAssertEqual(prepared.transform.originalWidth, 2)
        XCTAssertEqual(prepared.transform.originalHeight, 1)
    }

    func testBlankYOLOPixelBufferUsesOpaqueLetterboxColor() throws {
        let pixelBuffer = try ImageTensorFactory.blankYOLOPixelBuffer(size: 1)

        XCTAssertEqual(Array(pixelBytes(pixelBuffer)[0..<4]), [114, 114, 114, 255])
    }

    func testEmbeddingProductionTensorMatchesChannelNormalization() throws {
        let rgba: [UInt8] = [255, 128, 0, 255]
        let mean: [Float] = [0.485, 0.456, 0.406]
        let standardDeviation: [Float] = [0.229, 0.224, 0.225]
        let image = makeRGBAImage(width: 1, height: 1, pixels: rgba)
        let box = NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1)
        var tensor = [Float](repeating: 0, count: 3)

        try tensor.withUnsafeMutableBufferPointer { buffer in
            try ImageTensorFactory.embeddingTensor(
                image: image,
                normalizedBox: box,
                size: 1,
                into: buffer.baseAddress!
            )
        }

        XCTAssertEqual(tensor[0], (1 - mean[0]) / standardDeviation[0], accuracy: 0.000_001)
        XCTAssertEqual(tensor[1], (128.0 / 255.0 - mean[1]) / standardDeviation[1], accuracy: 0.000_001)
        XCTAssertEqual(tensor[2], -mean[2] / standardDeviation[2], accuracy: 0.000_001)
    }
}

private func pixelBytes(_ pixelBuffer: CVPixelBuffer) -> [UInt8] {
    CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
    let count = CVPixelBufferGetBytesPerRow(pixelBuffer) * CVPixelBufferGetHeight(pixelBuffer)
    return Array(
        UnsafeBufferPointer(
            start: CVPixelBufferGetBaseAddress(pixelBuffer)!.assumingMemoryBound(to: UInt8.self),
            count: count
        )
    )
}

private func makeRGBAImage(
    width: Int,
    height: Int,
    pixels: [UInt8]
) -> UIImage {
    precondition(pixels.count == width * height * 4)
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    let image = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )!
    return UIImage(cgImage: image)
}
