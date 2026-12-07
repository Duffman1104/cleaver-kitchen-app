import Core
import ImageIO
import UIKit
import Vision

/// Turns any photo (a downloaded page image, a tweet's media, a picked or
/// shared picture) into the one shape Cleaver stores as a recipe's hero:
/// a JPEG cropped to 4:3 — exactly the Library tile's shape, so nothing is
/// stretched and the detail screen shows it uncropped — at most 1600 px wide
/// and about 0.82 quality (typically 150–400 KB).
///
/// The crop is centred on the part of the photo the eye lands on first
/// (Vision attention saliency — normally the plate), not blindly on the middle,
/// and portrait shots lean toward the upper part, where a dish usually is.
///
/// Never throws: a photo that can't be decoded yields `nil` and the caller
/// imports the recipe without it.
enum RecipeImageProcessor {
    /// Decoded pixels are capped before any crop so a 48-megapixel original
    /// can't blow up memory (the share extension and importer both run
    /// under a small budget).
    private static let decodeMaxPixel = 2400
    private static let jpegQuality: CGFloat = 0.82

    /// - Parameter enforceMinimumSize: `true` for downloaded images (rejects
    ///   thumbnails, pixels and banner strips that would look bad); `false`
    ///   for a photo the user chose themselves.
    nonisolated static func process(_ data: Data, enforceMinimumSize: Bool = true) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // honours EXIF orientation
            kCGImageSourceThumbnailMaxPixelSize: decodeMaxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return render(decoded, enforceMinimumSize: enforceMinimumSize, originalSize: pixelSize(of: source))
    }

    nonisolated static func process(_ image: UIImage) -> Data? {
        guard let cg = normalizedCGImage(from: image) else { return nil }
        return render(cg, enforceMinimumSize: false, originalSize: nil)
    }

    // MARK: - Internals

    private nonisolated static func render(_ image: CGImage, enforceMinimumSize: Bool, originalSize: (Int, Int)?) -> Data? {
        let (originalW, originalH) = originalSize ?? (image.width, image.height)
        if enforceMinimumSize, !RecipeImageCandidates.isAcceptableSize(width: originalW, height: originalH) { return nil }

        let focus = focusPoint(of: image)
        let rect = RecipeImageGeometry.cropRect(width: image.width, height: image.height, focusX: focus.x, focusY: focus.y)
        guard let cropped = image.cropping(to: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)) else { return nil }
        let out = RecipeImageGeometry.outputSize(cropWidth: cropped.width, cropHeight: cropped.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true // transparent PNGs flatten onto white, not black
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: out.width, height: out.height), format: format)
        let rendered = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: out.width, height: out.height))
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: out.width, height: out.height))
        }
        return rendered.jpegData(compressionQuality: jpegQuality)
    }

    private nonisolated static func pixelSize(of source: CGImageSource) -> (Int, Int)? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
        return orientation >= 5 ? (h, w) : (w, h)
    }

    /// Draws a `UIImage` upright into a plain bitmap (a camera photo carries
    /// its rotation in metadata that `cropping(to:)` would ignore).
    private nonisolated static func normalizedCGImage(from image: UIImage) -> CGImage? {
        let longest = max(image.size.width, image.size.height) * image.scale
        let factor = longest > CGFloat(decodeMaxPixel) ? CGFloat(decodeMaxPixel) / longest : 1 / image.scale
        let size = CGSize(width: (image.size.width * image.scale * factor).rounded(), height: (image.size.height * image.scale * factor).rounded())
        guard size.width >= 1, size.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
    }

    /// Where to centre the 4:3 crop, as 0…1 fractions from the top-left.
    private nonisolated static func focusPoint(of image: CGImage) -> (x: Double, y: Double) {
        let isPortrait = image.height > image.width
        let fallback = (x: 0.5, y: isPortrait ? 0.4 : 0.5)
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let objects = request.results?.first?.salientObjects, !objects.isEmpty
        else { return fallback }
        // Union of what Vision found, weighted toward the most confident box.
        let best = objects.max { $0.confidence < $1.confidence } ?? objects[0]
        let box = best.boundingBox // normalised, origin bottom-left
        let x = Double(box.midX)
        let y = 1 - Double(box.midY)
        // A "salient" box that fills the whole frame says nothing — stay with the default.
        if box.width > 0.95 && box.height > 0.95 { return fallback }
        return (min(max(x, 0), 1), min(max(y, 0), 1))
    }
}
