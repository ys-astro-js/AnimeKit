@preconcurrency import onnxruntime_objc
import Accelerate
import CoreGraphics
import Foundation
import UIKit

struct LetterboxTransform: Sendable {
    let scale: Float
    let padX: Float
    let padY: Float
    let originalWidth: Int
    let originalHeight: Int
}

enum ImageTensorFactory {
    static func yoloTensor(image: UIImage, size: Int) throws -> (tensor: [Float], transform: LetterboxTransform) {
        var tensor = [Float](repeating: 0, count: 3 * size * size)
        let transform = try tensor.withUnsafeMutableBufferPointer { destination in
            try yoloTensor(image: image, size: size, into: destination.baseAddress!)
        }
        return (tensor, transform)
    }

    static func yoloTensor(
        image: UIImage,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws -> LetterboxTransform {
        let cgImage = try normalizedCGImage(image)
        let originalWidth = cgImage.width, originalHeight = cgImage.height
        let scale = min(Float(size) / Float(originalWidth), Float(size) / Float(originalHeight))
        let scaledWidth = Int((Float(originalWidth) * scale).rounded())
        let scaledHeight = Int((Float(originalHeight) * scale).rounded())
        let padX = (size - scaledWidth) / 2, padY = (size - scaledHeight) / 2
        let rgba = try renderRGBA(width: size, height: size, background: 114) { context in
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: padX, y: padY, width: scaledWidth, height: scaledHeight))
        }
        try normalizedPlanarRGB(
            rgba: rgba,
            width: size,
            height: size,
            maximum: [1, 1, 1, 1],
            minimum: [0, 0, 0, 0],
            into: destination
        )
        return LetterboxTransform(
            scale: scale,
            padX: Float(padX),
            padY: Float(padY),
            originalWidth: originalWidth,
            originalHeight: originalHeight
        )
    }

    static func ccipTensor(image: UIImage, normalizedBox: NormalizedBox, size: Int) throws -> [Float] {
        let crop = try croppedImage(image: image, normalizedBox: normalizedBox)
        return try ccipTensor(croppedImage: crop, size: size)
    }

    static func ccipTensor(
        image: UIImage,
        normalizedBox: NormalizedBox,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        let crop = try croppedImage(image: image, normalizedBox: normalizedBox)
        try ccipTensor(croppedImage: crop, size: size, into: destination)
    }

    static func croppedImage(image: UIImage, normalizedBox: NormalizedBox) throws -> UIImage {
        let source = try normalizedCGImage(image)
        let rect = CGRect(
            x: normalizedBox.cgRect.minX * CGFloat(source.width), y: normalizedBox.cgRect.minY * CGFloat(source.height),
            width: normalizedBox.cgRect.width * CGFloat(source.width), height: normalizedBox.cgRect.height * CGFloat(source.height)
        ).integral.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        guard !rect.isEmpty, let crop = source.cropping(to: rect) else { throw AnalysisError.imageUnavailable }
        return UIImage(cgImage: crop, scale: 1, orientation: .up)
    }

    static func ccipTensor(croppedImage: UIImage, size: Int) throws -> [Float] {
        var tensor = [Float](repeating: 0, count: 3 * size * size)
        try tensor.withUnsafeMutableBufferPointer { destination in
            try ccipTensor(
                croppedImage: croppedImage,
                size: size,
                into: destination.baseAddress!
            )
        }
        return tensor
    }

    static func ccipTensor(
        croppedImage: UIImage,
        size: Int,
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        let crop = try normalizedCGImage(croppedImage)
        let rgba = try renderRGBA(width: size, height: size, background: 0) { context in
            context.interpolationQuality = .medium
            context.draw(crop, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]
        let minimum = zip(mean, standardDeviation).map { -$0 / $1 }
        let maximum = zip(mean, standardDeviation).map { (1 - $0) / $1 }
        try normalizedPlanarRGB(
            rgba: rgba,
            width: size,
            height: size,
            maximum: maximum + [1],
            minimum: minimum + [0],
            into: destination
        )
    }

    private static func normalizedCGImage(_ image: UIImage) throws -> CGImage {
        let normalized = image.normalizedForPixelCoordinates()
        guard let cgImage = normalized.cgImage else { throw AnalysisError.imageUnavailable }
        return cgImage
    }

    static func renderRGBA(width: Int, height: Int, background: UInt8, draw: (CGContext) -> Void) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else { throw AnalysisError.imageUnavailable }
        let backgroundComponent = CGFloat(background) / 255
        context.setFillColor(
            red: backgroundComponent,
            green: backgroundComponent,
            blue: backgroundComponent,
            alpha: 1
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // CGContext writes the source CGImage's first scanline into the first
        // backing row. Flipping here mirrors the model input vertically while
        // the saved/displayed bounding box remains in the original coordinate space.
        draw(context)
        return pixels
    }

    static func yoloNCHW(rgba: [UInt8], width: Int, height: Int) throws -> [Float] {
        try normalizedPlanarRGB(
            rgba: rgba,
            width: width,
            height: height,
            maximum: [1, 1, 1, 1],
            minimum: [0, 0, 0, 0]
        )
    }

    static func ccipNCHW(rgba: [UInt8], width: Int, height: Int) throws -> [Float] {
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]
        let minimum = zip(mean, standardDeviation).map { -$0 / $1 }
        let maximum = zip(mean, standardDeviation).map { (1 - $0) / $1 }
        return try normalizedPlanarRGB(
            rgba: rgba,
            width: width,
            height: height,
            maximum: maximum + [1],
            minimum: minimum + [0]
        )
    }

    private static func normalizedPlanarRGB(
        rgba: [UInt8],
        width: Int,
        height: Int,
        maximum: [Float],
        minimum: [Float]
    ) throws -> [Float] {
        guard width > 0,
              height > 0,
              rgba.count == width * height * 4,
              maximum.count == 4,
              minimum.count == 4 else {
            throw AnalysisError.imageUnavailable
        }
        let plane = width * height
        var result = [Float](repeating: 0, count: plane * 3)
        try result.withUnsafeMutableBufferPointer { destination in
            try normalizedPlanarRGB(
                rgba: rgba,
                width: width,
                height: height,
                maximum: maximum,
                minimum: minimum,
                into: destination.baseAddress!
            )
        }
        return result
    }

    private static func normalizedPlanarRGB(
        rgba: [UInt8],
        width: Int,
        height: Int,
        maximum: [Float],
        minimum: [Float],
        into destination: UnsafeMutablePointer<Float>
    ) throws {
        guard width > 0,
              height > 0,
              rgba.count == width * height * 4,
              maximum.count == 4,
              minimum.count == 4 else {
            throw AnalysisError.imageUnavailable
        }
        let plane = width * height
        var discardedAlpha = [Float](repeating: 0, count: plane)
        let error = rgba.withUnsafeBytes { sourceBytes in
            discardedAlpha.withUnsafeMutableBytes { alphaBytes in
                maximum.withUnsafeBufferPointer { maximumValues in
                    minimum.withUnsafeBufferPointer { minimumValues in
                        var source = vImage_Buffer(
                            data: UnsafeMutableRawPointer(mutating: sourceBytes.baseAddress!),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * 4
                        )
                        var red = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var green = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination.advanced(by: plane)),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var blue = vImage_Buffer(
                            data: UnsafeMutableRawPointer(destination.advanced(by: plane * 2)),
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        var alpha = vImage_Buffer(
                            data: alphaBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: width * MemoryLayout<Float>.stride
                        )
                        // The source is RGBA. Mapping the ARGB converter's output arguments
                        // in byte order writes R, G, and B directly into the NCHW planes.
                        return vImageConvert_ARGB8888toPlanarF(
                            &source,
                            &red,
                            &green,
                            &blue,
                            &alpha,
                            maximumValues.baseAddress!,
                            minimumValues.baseAddress!,
                            vImage_Flags(kvImageNoFlags)
                        )
                    }
                }
            }
        }
        guard error == kvImageNoError else { throw AnalysisError.imageUnavailable }
    }
}

