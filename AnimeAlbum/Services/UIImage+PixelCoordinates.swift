import UIKit

extension UIImage {
    /// Returns an orientation-up, scale-1 image whose CGImage pixel coordinates
    /// match the coordinates used by detection, cropping, and SwiftUI overlays.
    func normalizedForPixelCoordinates() -> UIImage {
        if imageOrientation == .up, scale == 1, cgImage != nil {
            return self
        }

        let rawPixelSize: CGSize
        if let cgImage {
            rawPixelSize = CGSize(width: cgImage.width, height: cgImage.height)
        } else {
            rawPixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        }
        let swapsDimensions: Bool
        switch imageOrientation {
        case .left, .leftMirrored, .right, .rightMirrored:
            swapsDimensions = true
        default:
            swapsDimensions = false
        }
        let orientedPixelSize = swapsDimensions
            ? CGSize(width: rawPixelSize.height, height: rawPixelSize.width)
            : rawPixelSize

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: orientedPixelSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: orientedPixelSize))
        }
    }
}
