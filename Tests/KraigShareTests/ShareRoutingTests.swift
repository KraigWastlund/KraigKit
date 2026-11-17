import XCTest
@testable import KraigShare

final class ShareRoutingTests: XCTestCase {
    func testRoutingTable() {
        let rows: [(String?, ShareDestination, ShareFormat, ShareLinkPlacement)] = [
            ("com.apple.UIKit.activity.Message", .messages, .richLink, .metadata),
            ("com.apple.MobileSMS", .messages, .richLink, .metadata),
            ("com.kraigkit.share.instagram-stories", .instagramStories, .verticalImage, .sticker),
            ("com.burbn.instagram.shareextension", .instagramStories, .verticalImage, .sticker),
            ("com.kraigkit.share.facebook-stories", .facebookStories, .verticalImage, .sticker),
            ("com.kraigkit.share.tiktok", .tiktok, .verticalImage, .pasteboard),
            ("com.zhiliaoapp.musically.ShareExtension", .tiktok, .verticalImage, .pasteboard),
            ("com.atebits.Tweetie2.ShareExtension", .x, .cardAndText, .caption),
            ("com.apple.UIKit.activity.PostToTwitter", .x, .cardAndText, .caption),
            ("com.burbn.barcelona.ShareExtension", .threads, .cardAndText, .caption),
            ("net.whatsapp.WhatsApp.ShareExtension", .whatsApp, .cardAndText, .caption),
            ("com.apple.UIKit.activity.Mail", .mail, .cardAndText, .caption),
            ("com.tinyspeck.chatlyio.share", .slack, .cardAndText, .caption),
            ("com.apple.UIKit.activity.SaveToCameraRoll", .photos, .cardImage, .copiedWithImage),
            ("com.apple.UIKit.activity.CopyToPasteboard", .copy, .cardImage, .copiedWithImage),
            (nil, .other, .cardAndText, .caption),
            ("com.example.unknown", .other, .cardAndText, .caption),
        ]
        for row in rows {
            let destination = ShareRouter.destination(forActivityType: row.0)
            let route = ShareRouter.route(for: destination, hasVerticalClip: false)
            XCTAssertEqual(destination, row.1, row.0 ?? "nil")
            XCTAssertEqual(route.format, row.2, row.0 ?? "nil")
            XCTAssertEqual(route.linkPlacement, row.3, row.0 ?? "nil")
            XCTAssertEqual(route.campaignToken, destination.campaignToken)
        }
    }

    func testClipChangesStoriesAndTikTokOnly() {
        let clip = ShareRouter.route(for: .tiktok, hasVerticalClip: true)
        XCTAssertEqual(clip.format, .verticalClip)
        XCTAssertEqual(clip.campaignToken, "share-tiktok")
        XCTAssertEqual(ShareRouter.route(for: .instagramStories, hasVerticalClip: true).format, .verticalClip)
        XCTAssertEqual(ShareRouter.route(for: .messages, hasVerticalClip: true).format, .richLink)
        XCTAssertEqual(ShareRouter.route(for: .x, hasVerticalClip: true).format, .cardAndText)
    }

    func testCustomActivitiesStayHiddenWithoutAnInstallOrAppID() {
        XCTAssertFalse(ShareActivityAvailability.offersInstagramStories(facebookAppID: nil, canOpenStories: true))
        XCTAssertFalse(ShareActivityAvailability.offersInstagramStories(facebookAppID: "  ", canOpenStories: true))
        XCTAssertFalse(ShareActivityAvailability.offersFacebookStories(facebookAppID: "123", canOpenStories: false))
        XCTAssertTrue(ShareActivityAvailability.offersInstagramStories(facebookAppID: "123", canOpenStories: true))
        XCTAssertFalse(ShareActivityAvailability.offersTikTok(canOpenTikTok: false))
        XCTAssertTrue(ShareActivityAvailability.offersTikTok(canOpenTikTok: true))
    }

    func testShareLogOmitsCaptionPathAndTokens() {
        let line = ShareEventLog.line(
            completed: true,
            destination: .tiktok,
            format: .verticalClip,
            activityType: "com.kraigkit.share.tiktok"
        )
        XCTAssertEqual(line, "share completed true destination tiktok format verticalClip activity com.kraigkit.share.tiktok")
        XCTAssertFalse(line.contains("provider"))
        XCTAssertFalse(line.contains("/level"))
        XCTAssertEqual(ShareEventLog.sanitizedActivity("ada@example.com token=secret"), "unknown")
        XCTAssertEqual(ShareEventLog.sanitizedActivity(String(repeating: "a", count: 90)), "unknown")
    }
}
