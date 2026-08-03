import CoreGraphics
import UIKit

struct PDQHash: Hashable, Sendable {
    static let bitCount = 256
    static let wordCount = 4

    let words: [UInt64]

    init(words: [UInt64]) {
        precondition(words.count == Self.wordCount)
        self.words = words
    }

    func hammingDistance(to other: PDQHash) -> Int {
        zip(words, other.words).reduce(0) {
            $0 + ($1.0 ^ $1.1).nonzeroBitCount
        }
    }
}

struct PDQHashValue: Hashable, Sendable {
    let hash: PDQHash
    let quality: Int
}

enum PDQHasher {
    static func hash(_ image: UIImage) throws -> PDQHashValue {
        let normalized = image.normalizedForPixelCoordinates()
        guard let cgImage = normalized.cgImage else {
            throw AnalysisError.imageUnavailable
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width >= 5,
              height >= 5,
              width <= Int(Int32.max) / 4,
              height <= Int(Int32.max) else {
            throw AnalysisError.imageUnavailable
        }

        let (pixelCount, pixelCountOverflow) = width.multipliedReportingOverflow(
            by: height
        )
        let (byteCount, byteCountOverflow) = pixelCount.multipliedReportingOverflow(
            by: 4
        )
        guard !pixelCountOverflow, !byteCountOverflow else {
            throw AnalysisError.imageUnavailable
        }

        var rgba = [UInt8](repeating: 0, count: byteCount)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw AnalysisError.imageUnavailable
        }
        let rendered = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue
            ) else {
                return false
            }
            context.setFillColor(
                red: 0,
                green: 0,
                blue: 0,
                alpha: 1
            )
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Direct CGImage drawing preserves the scanline order validated
            // against Meta's C++ regression hashes; applying a UIKit-style
            // y-axis transform would hash a vertically flipped image.
            context.draw(
                cgImage,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            context.flush()
            return true
        }
        guard rendered else { throw AnalysisError.imageUnavailable }
        return try hash(rgba: rgba, width: width, height: height)
    }

    static func hash(
        rgba: [UInt8],
        width: Int,
        height: Int
    ) throws -> PDQHashValue {
        let (pixelCount, pixelCountOverflow) = width.multipliedReportingOverflow(
            by: height
        )
        let (byteCount, byteCountOverflow) = pixelCount.multipliedReportingOverflow(
            by: 4
        )
        guard width >= 5,
              height >= 5,
              width <= Int(Int32.max) / 4,
              height <= Int(Int32.max),
              !pixelCountOverflow,
              !byteCountOverflow,
              rgba.count == byteCount else {
            throw AnalysisError.imageUnavailable
        }

        var words = [UInt64](repeating: 0, count: PDQHash.wordCount)
        var quality: Int32 = 0
        let succeeded = rgba.withUnsafeBufferPointer { pixels in
            words.withUnsafeMutableBufferPointer { output in
                AAPDQHashRGBA(
                    pixels.baseAddress,
                    Int32(width),
                    Int32(height),
                    Int32(width * 4),
                    output.baseAddress,
                    &quality
                )
            }
        }
        guard succeeded else { throw AnalysisError.imageUnavailable }
        return PDQHashValue(
            hash: PDQHash(words: words),
            quality: Int(quality)
        )
    }
}
