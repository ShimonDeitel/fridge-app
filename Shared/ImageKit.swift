import UIKit
import ImageIO

/// Builds the instant-photo card that gets sent, and reads photos back small enough for a widget.
enum ImageKit {
    /// The card's proportions: a square photo with a thin border and a deep strip at the bottom
    /// for a handwritten line. Every view that shows a card uses these numbers.
    static let cardWidth: CGFloat = 1080
    static let border: CGFloat = 48
    static var photoSide: CGFloat { cardWidth - border * 2 }
    static let strip: CGFloat = 272
    static var cardHeight: CGFloat { border + photoSide + strip }
    static var aspect: CGFloat { cardWidth / cardHeight }
    static let paper = UIColor(red: 0.996, green: 0.992, blue: 0.980, alpha: 1)

    /// Turns any photo upright, crops the middle square and scales it to the card's photo size.
    static func squarePhoto(_ image: UIImage, side: CGFloat = photoSide) -> UIImage {
        let size = image.size
        let edge = min(size.width, size.height)
        let crop = CGRect(x: (size.width - edge) / 2, y: (size.height - edge) / 2, width: edge, height: edge)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = side / edge
            image.draw(in: CGRect(x: -crop.minX * scale, y: -crop.minY * scale, width: size.width * scale, height: size.height * scale))
        }
    }

    /// The finished card: paper, the photo, and the drawing laid into the bottom strip.
    static func card(photo: UIImage, drawing: UIImage?) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: cardWidth, height: cardHeight)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            paper.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let square = squarePhoto(photo)
            square.draw(in: CGRect(x: border, y: border, width: photoSide, height: photoSide))
            if let drawing {
                drawing.draw(in: CGRect(x: 0, y: border + photoSide, width: cardWidth, height: strip))
            }
        }
    }

    static func jpeg(_ image: UIImage) -> Data? {
        image.jpegData(compressionQuality: 0.74)
    }

    /// Reads a stored photo at a small size without loading the whole file (widgets have little memory).
    static func thumbnail(at url: URL, maxPixel: CGFloat) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return nil }
        return UIImage(cgImage: image)
    }
}
