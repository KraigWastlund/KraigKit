import CoreGraphics
import Foundation
import ImageIO

/// Turns one picked or pre-captured image into a JPEG for the feedback callable.
/// The new file has no source metadata, so EXIF and GPS are not copied.
enum FeedbackScreenshotEncoder {
    static let maximumEdge: CGFloat = 1920
    static let jpegQuality: CGFloat = 0.7
    /// About 1.5 MB.
    static let maximumBytes = 1_572_864

    static func jpeg(
        from data: Data,
        maximumEdge: CGFloat = maximumEdge,
        quality: CGFloat = jpegQuality,
        maximumBytes: Int = maximumBytes
    ) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let edgeLimit = max(1, maximumEdge)
        let byteLimit = max(1, maximumBytes)
        var edge = edgeLimit
        var currentQuality = min(1, max(0.05, quality))
        var encoded = encode(scaled(image, maxEdge: edge) ?? image, quality: currentQuality)
        var attempts = 0
        while let bytes = encoded, bytes.count > byteLimit, attempts < 8 {
            attempts += 1
            edge = max(320, edge * 0.75)
            currentQuality = max(0.35, currentQuality - 0.1)
            encoded = encode(scaled(image, maxEdge: edge) ?? image, quality: currentQuality)
            if edge <= 320, currentQuality <= 0.35 { break }
        }
        guard let encoded, encoded.count <= byteLimit, isJPEG(encoded) else { return nil }
        return encoded
    }

    static func isJPEG(_ data: Data) -> Bool {
        data.count >= 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF
    }

    /// True if the file carries location, camera, or capture-time metadata.
    /// ImageIO always writes a small Exif block with pixel sizes, so the block alone is not checked.
    static func containsPrivateMetadata(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return false
        }
        if properties[kCGImagePropertyGPSDictionary] != nil { return true }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           tiff[kCGImagePropertyTIFFMake] != nil || tiff[kCGImagePropertyTIFFModel] != nil {
            return true
        }
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
           exif[kCGImagePropertyExifDateTimeOriginal] != nil || exif[kCGImagePropertyExifMakerNote] != nil {
            return true
        }
        return false
    }

    static func pixelSize(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return (image.width, image.height)
    }

    private static func scaled(_ image: CGImage, maxEdge: CGFloat) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let longest = max(width, height)
        guard longest > 0 else { return nil }
        let scale = longest > maxEdge ? maxEdge / longest : 1
        let newWidth = max(1, Int((width * scale).rounded()))
        let newHeight = max(1, Int((height * scale).rounded()))
        if newWidth == image.width, newHeight == image.height { return image }
        guard let context = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return context.makeImage()
    }

    private static func encode(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let properties = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
