import CoreGraphics
import ImageIO
import XCTest
@testable import KraigFeedback

final class FeedbackScreenshotTests: XCTestCase {
    func testJPEGStripsExifAndFitsTheLongEdge() throws {
        let wide = try taggedJPEG(width: 2400, height: 800)
        XCTAssertTrue(FeedbackScreenshotEncoder.containsPrivateMetadata(wide))
        let jpeg = try XCTUnwrap(FeedbackScreenshotEncoder.jpeg(from: wide))
        XCTAssertTrue(FeedbackScreenshotEncoder.isJPEG(jpeg))
        XCTAssertFalse(FeedbackScreenshotEncoder.containsPrivateMetadata(jpeg))
        XCTAssertLessThanOrEqual(jpeg.count, FeedbackScreenshotEncoder.maximumBytes)
        let size = try XCTUnwrap(FeedbackScreenshotEncoder.pixelSize(jpeg))
        XCTAssertLessThanOrEqual(max(size.width, size.height), 1920)
        XCTAssertGreaterThan(size.width, size.height)
    }

    func testTinyByteCapDropsTheImage() throws {
        let image = try png(width: 64, height: 64)
        XCTAssertNil(FeedbackScreenshotEncoder.jpeg(from: image, maximumBytes: 20))
    }

    func testPayloadOmitsAMissingScreenshotAndSendsBase64WhenPresent() throws {
        let device = FeedbackDeviceInfo(
            appID: "test.app",
            version: "1",
            build: "2",
            systemVersion: "17.0",
            deviceModel: "iPhone",
            channel: .production
        )
        let plain = FeedbackPayload(
            report: FeedbackReport(message: "Hello", logs: [], device: device),
            rateLimitKey: "rate-key-abc12345"
        )
        XCTAssertNil(plain.wire["screenshot"])

        let jpeg = try XCTUnwrap(FeedbackScreenshotEncoder.jpeg(from: png(width: 32, height: 16)))
        let withImage = FeedbackPayload(
            report: FeedbackReport(message: "Hello", logs: [], device: device, screenshotJPEG: jpeg),
            rateLimitKey: "rate-key-abc12345"
        )
        let encoded = try XCTUnwrap(withImage.wire["screenshot"] as? String)
        XCTAssertEqual(encoded, jpeg.base64EncodedString())
        XCTAssertFalse(encoded.isEmpty)
    }

    /// A JPEG carrying GPS, camera, and capture-time metadata, like a photo from the library.
    private func taggedJPEG(width: Int, height: Int) throws -> Data {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(try png(width: width, height: height) as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 40.76,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 111.89,
                kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: "iPhone 16 Pro",
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:01 15:00:00",
            ],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func png(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        let gps = [
            kCGImagePropertyGPSLatitude: 37.7,
            kCGImagePropertyGPSLatitudeRef: "N",
        ] as CFDictionary
        let properties = [kCGImagePropertyGPSDictionary: gps] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
