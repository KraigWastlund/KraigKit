import KraigLogging
import XCTest
@testable import KraigShare

@MainActor
final class SharePayloadTests: XCTestCase {
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private var config: ShareLinkConfig {
        ShareLinkConfig(universalLinkHost: "links.example.com", appStoreID: "1234567890", providerToken: "provider-token")
    }

    func testProvidersRunOnlyForTheChosenFormat() {
        let counts = CallCounts()
        let payload = SharePayload(
            title: "Sample",
            caption: "A sample image",
            path: "/level/3",
            altText: "Sample card",
            cardImage: {
                counts.card += 1
                return self.png
            },
            verticalImage: {
                counts.vertical += 1
                return self.png
            },
            verticalClip: {
                counts.clip += 1
                return URL(fileURLWithPath: "/tmp/clip.mp4")
            }
        )

        let messages = ShareItemBuilder.build(payload: payload, config: config, destination: .messages)
        XCTAssertEqual(counts.card, 1)
        XCTAssertEqual(counts.vertical, 0)
        XCTAssertEqual(counts.clip, 0)
        XCTAssertEqual(messages.route.format, .richLink)
        XCTAssertTrue(messages.usesLinkMetadata)
        XCTAssertEqual(messages.url?.absoluteString, "https://links.example.com/level/3?pt=provider-token&ct=share-messages")
        XCTAssertNil(messages.text)
        XCTAssertEqual(messages.media, .card)
        XCTAssertEqual(ShareImageEncoding.altText(in: messages.imageData ?? Data()), "Sample card")

        let x = ShareItemBuilder.build(payload: payload, config: config, destination: .x)
        XCTAssertEqual(x.route.format, .cardAndText)
        XCTAssertEqual(x.text, "A sample image — https://links.example.com/level/3?pt=provider-token&ct=share-x")
        XCTAssertEqual(counts.vertical, 0)
        XCTAssertEqual(counts.clip, 0)

        let tiktok = ShareItemBuilder.build(payload: payload, config: config, destination: .tiktok)
        XCTAssertEqual(tiktok.route.format, .verticalClip)
        XCTAssertEqual(tiktok.media, .verticalClip)
        XCTAssertEqual(tiktok.clipURL?.lastPathComponent, "clip.mp4")
        XCTAssertEqual(counts.vertical, 0)
        XCTAssertTrue(tiktok.copiesLinkToPasteboard)
        XCTAssertTrue(tiktok.text?.contains("ct=share-tiktok") ?? false)

        let photos = ShareItemBuilder.build(payload: payload, config: config, destination: .photos)
        XCTAssertEqual(photos.route.format, .cardImage)
        XCTAssertTrue(photos.copiesLinkToPasteboard)
        XCTAssertTrue(photos.text?.contains("apps.apple.com") == false)
        XCTAssertTrue(photos.text?.contains("links.example.com") ?? false)
    }

    func testVerticalStillIsUsedWhenThereIsNoClip() {
        let payload = SharePayload(
            title: "Still",
            caption: "Portrait",
            path: "/g/1",
            altText: "Portrait still",
            cardImage: { self.png },
            verticalImage: { self.png },
            verticalClip: { nil }
        )
        let item = ShareItemBuilder.build(payload: payload, config: config, destination: .instagramStories)
        XCTAssertEqual(item.media, .verticalImage)
        XCTAssertEqual(item.route.linkPlacement, .sticker)
        XCTAssertEqual(item.route.campaignToken, "share-instagram-stories")
    }

    func testShareLogLineDoesNotIncludeTheCaption() {
        let log = Log(subsystem: "test.share", minimumLevel: .info)
        let line = ShareEventLog.line(completed: false, destination: .mail, format: .cardAndText, activityType: "com.apple.UIKit.activity.Mail")
        log.info("\(line, privacy: .public)", category: "share")
        let stored = log.recentEntries.map(\.message).joined()
        XCTAssertTrue(stored.contains("destination mail"))
        XCTAssertFalse(stored.contains("A sample image"))
        XCTAssertFalse(stored.contains("provider-token"))
    }
}

private final class CallCounts: @unchecked Sendable {
    var card = 0
    var vertical = 0
    var clip = 0
}
