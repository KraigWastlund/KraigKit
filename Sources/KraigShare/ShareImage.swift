import Foundation
import ImageIO
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum ShareImageEncoding {
    /// Writes `altText` into the PNG description fields. Empty text returns `pngData` unchanged.
    static func pngDataByEmbeddingAltText(in pngData: Data, altText: String) -> Data {
        let text = altText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return pngData }
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return pngData
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return pngData
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFImageDescription: text,
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCCaptionAbstract: text,
            ],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return pngData }
        return output as Data
    }

    static func altText(in pngData: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let description = tiff[kCGImagePropertyTIFFImageDescription] as? String,
           !description.isEmpty {
            return description
        }
        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any],
           let caption = iptc[kCGImagePropertyIPTCCaptionAbstract] as? String,
           !caption.isEmpty {
            return caption
        }
        return nil
    }
}

#if os(iOS)
/// Draws a single line of caller-supplied text along the bottom of an image.
/// Colors are parameters. This is not a card template.
@MainActor
public enum ShareImageFooter {
    public static func addingFooter(
        to image: UIImage,
        text: String,
        textColor: UIColor = .white,
        barColor: UIColor = UIColor(white: 0, alpha: 0.55)
    ) -> UIImage {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, image.size.width > 1, image.size.height > 1 else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(at: .zero)
            let barHeight = min(max(image.size.height * 0.12, 36), image.size.height * 0.22)
            let bar = CGRect(x: 0, y: image.size.height - barHeight, width: image.size.width, height: barHeight)
            barColor.setFill()
            UIBezierPath(rect: bar).fill()
            let font = UIFont.systemFont(ofSize: min(barHeight * 0.38, 28), weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
            ]
            let inset = bar.insetBy(dx: 16, dy: 6)
            (line as NSString).draw(in: inset, withAttributes: attributes)
        }
    }
}
#endif
