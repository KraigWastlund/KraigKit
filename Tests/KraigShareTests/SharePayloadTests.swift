import KraigLogging
import LinkPresentation
import UIKit
import UniformTypeIdentifiers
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

    func testPayloadCampaignReachesTheLinkAndTheRoute() {
        let payload = SharePayload(
            title: "Boing",
            caption: "Share Boing",
            path: "/settings",
            cardImage: { self.png },
            campaign: .exact("settings_share")
        )
        let messages = ShareItemBuilder.build(payload: payload, config: config, destination: .messages)
        let mail = ShareItemBuilder.build(payload: payload, config: config, destination: .mail)
        XCTAssertEqual(messages.url?.absoluteString, "https://links.example.com/settings?pt=provider-token&ct=settings_share")
        XCTAssertEqual(messages.route.campaignToken, "settings_share")
        XCTAssertTrue(mail.text?.contains("ct=settings_share") ?? false)
        XCTAssertEqual(mail.route.campaignToken, "settings_share")
        let line = ShareEventLog.line(completed: true, destination: .messages, format: .richLink, activityType: "com.apple.UIKit.activity.Message")
        XCTAssertFalse(line.contains("settings_share"))
    }

    func testShareLogLineDoesNotIncludeTheCaption() {
        let log = Log(subsystem: "test.share", minimumLevel: .info)
        let line = ShareEventLog.line(completed: false, destination: .mail, format: .cardAndText, activityType: "com.apple.UIKit.activity.Mail")
        log.info("\(line, privacy: .public)", category: "share")
        let stored = log.recentEntries.map(\.message).joined()
        XCTAssertTrue(stored.contains("destination mail"))
        XCTAssertFalse(stored.contains("A sample image"))
        XCTAssertFalse(stored.contains("provider-token"))
        XCTAssertFalse(stored.contains("sunday-loop.gpx"))
        XCTAssertFalse(stored.contains("/tmp/ride"))
    }

    func testMessagesMetadataIsAttachedToTheSmartLinkItem() {
        let payload = SharePayload(
            title: "Sunday loop",
            caption: "A ride",
            path: "/ride/9",
            altText: "Route card",
            cardImage: { self.png }
        )
        let metadata = ShareLinkPreview.messagesMetadata(payload: payload, config: config)
        XCTAssertEqual(metadata?.url?.host, "links.example.com")
        XCTAssertEqual(metadata?.originalURL?.host, "links.example.com")
        XCTAssertNotEqual(metadata?.url?.host, "apps.apple.com")
        XCTAssertEqual(metadata?.title, "Sunday loop")
        XCTAssertNotNil(metadata?.imageProvider)
        XCTAssertNotNil(metadata?.iconProvider)

        let source = ShareTextItemSource(payload: payload, config: config, session: ShareSession())
        let controller = UIActivityViewController(activityItems: [" "], applicationActivities: nil)
        let fromSource = source.activityViewControllerLinkMetadata(controller)
        XCTAssertEqual(fromSource?.url, metadata?.url)
        let item = source.activityViewController(controller, itemForActivityType: .message) as? URL
        XCTAssertEqual(item, metadata?.url)
    }

    func testFileRidesWithMessagesAndMailAndIsOmittedElsewhere() {
        let file = ShareFile(
            fileURL: URL(fileURLWithPath: "/tmp/ride/sunday-loop.gpx"),
            typeIdentifier: "com.topografix.gpx",
            fallbackTypeIdentifier: "public.xml",
            suggestedName: "/tmp/ride/sunday-loop.gpx"
        )
        XCTAssertEqual(file.resolvedSuggestedName, "sunday-loop.gpx")
        if UTType("com.topografix.gpx") != nil {
            XCTAssertEqual(file.resolvedTypeIdentifier, "com.topografix.gpx")
        } else {
            XCTAssertEqual(file.resolvedTypeIdentifier, "public.xml")
        }
        let unknown = ShareFile(
            fileURL: URL(fileURLWithPath: "/tmp/ride/notes.xml"),
            typeIdentifier: "com.example.not-a-real-uti",
            fallbackTypeIdentifier: "public.xml"
        )
        XCTAssertEqual(unknown.resolvedTypeIdentifier, "public.xml")

        XCTAssertTrue(ShareRouter.offersFile(for: .messages))
        XCTAssertTrue(ShareRouter.offersFile(for: .mail))
        XCTAssertTrue(ShareRouter.offersFile(for: .other))
        XCTAssertFalse(ShareRouter.offersFile(for: .instagramStories))
        XCTAssertFalse(ShareRouter.offersFile(for: .tiktok))
        XCTAssertFalse(ShareRouter.offersFile(for: .photos))
        XCTAssertFalse(ShareRouter.offersFile(for: .x))
        XCTAssertFalse(ShareRouter.offersFile(for: .whatsApp))

        let payload = SharePayload(
            title: "Sunday loop",
            caption: "A ride",
            path: "/ride/9",
            cardImage: { self.png },
            file: file
        )
        let source = ShareFileItemSource(payload: payload, config: config, session: ShareSession())
        let controller = UIActivityViewController(activityItems: [" "], applicationActivities: nil)
        let messages = source.activityViewController(controller, itemForActivityType: .message) as? NSItemProvider
        XCTAssertEqual(messages?.suggestedName, "sunday-loop.gpx")
        XCTAssertEqual(
            source.activityViewController(controller, dataTypeIdentifierForActivityType: .message),
            file.resolvedTypeIdentifier
        )
        let mail = source.activityViewController(controller, itemForActivityType: .mail)
        XCTAssertNotNil(mail)
        let stories = source.activityViewController(
            controller,
            itemForActivityType: UIActivity.ActivityType(ShareRouter.instagramStoriesActivity)
        )
        XCTAssertNil(stories)
    }
}

private final class CallCounts: @unchecked Sendable {
    var card = 0
    var vertical = 0
    var clip = 0
}
