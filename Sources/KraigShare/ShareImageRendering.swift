import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Renders a view the app supplies to PNG data. The kit does not choose the view's layout.
@MainActor
public enum ShareImageRendering {
    public static func pngData<Content: View>(of view: Content, size: CGSize, scale: CGFloat) -> Data? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        #if os(iOS)
        return renderer.uiImage?.pngData()
        #elseif os(macOS)
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .png, properties: [:])
        #else
        return nil
        #endif
    }
}
