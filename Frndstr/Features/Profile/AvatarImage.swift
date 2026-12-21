import ImageIO
import UIKit

/// Turns a picked photo into a profile photo: center-cropped, 512 px square JPEG. Runs off the main actor.
nonisolated enum AvatarImage {
    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? { String(localized: "This photo couldn't be read.") }
    }

    @concurrent
    static func prepare(data: Data) async throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1024,
              ] as CFDictionary)
        else { throw Failure.unreadable }

        let side = min(image.width, image.height)
        let crop = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        guard let square = image.cropping(to: crop) else { throw Failure.unreadable }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).jpegData(withCompressionQuality: 0.85) { _ in
            UIImage(cgImage: square).draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
        }
    }
}
