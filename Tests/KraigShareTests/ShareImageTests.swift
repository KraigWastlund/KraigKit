import SwiftUI
import XCTest
#if os(iOS)
import UIKit
#endif
@testable import KraigShare

@MainActor
final class ShareImageTests: XCTestCase {
    func testAltTextRoundTripAndEmptyTextIsUnchanged() {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
        XCTAssertEqual(ShareImageEncoding.pngDataByEmbeddingAltText(in: png, altText: "  "), png)
        let encoded = ShareImageEncoding.pngDataByEmbeddingAltText(in: png, altText: "Score card")
        XCTAssertEqual(ShareImageEncoding.altText(in: encoded), "Score card")
        XCTAssertNil(ShareImageEncoding.altText(in: Data([0, 1, 2])))
    }

    #if os(iOS)
    func testFooterKeepsTheImageSizeAndSkipsEmptyText() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80))
        let image = renderer.image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }
        let same = ShareImageFooter.addingFooter(to: image, text: "  ")
        XCTAssertEqual(same.size, image.size)
        let footed = ShareImageFooter.addingFooter(to: image, text: "Get Example on the App Store")
        XCTAssertEqual(footed.size, image.size)
        XCTAssertNotEqual(footed.pngData(), image.pngData())
    }
    #endif

    func testRendererProducesSampleImageData() {
        let data = ShareImageRendering.pngData(
            of: Color.gray.frame(width: 24, height: 24),
            size: CGSize(width: 24, height: 24),
            scale: 1
        )
        XCTAssertNotNil(data)
        XCTAssertGreaterThan(data?.count ?? 0, 8)
    }
}
