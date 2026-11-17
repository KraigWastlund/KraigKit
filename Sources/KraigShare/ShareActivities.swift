#if os(iOS)
import LinkPresentation
import UIKit

public struct ShareAnchor {
    public var sourceView: UIView?
    public var sourceRect: CGRect?
    public var barButtonItem: UIBarButtonItem?

    public init(sourceView: UIView? = nil, sourceRect: CGRect? = nil, barButtonItem: UIBarButtonItem? = nil) {
        self.sourceView = sourceView
        self.sourceRect = sourceRect
        self.barButtonItem = barButtonItem
    }
}

/// Values that can cross `MainActor.assumeIsolated`. `Any` and `LPLinkMetadata` cannot,
/// so the UIKit objects are built after the hop.
private enum ActivityItemValue: Sendable {
    case none
    case text(String)
    case url(URL)
    case png(Data)

    var object: Any? {
        switch self {
        case .none:
            nil
        case .text(let text):
            text
        case .url(let url):
            url
        case .png(let data):
            UIImage(data: data)
        }
    }
}

private struct LinkPreviewParts: Sendable {
    var url: URL
    var title: String
    var png: Data?

    func metadata() -> LPLinkMetadata {
        let metadata = LPLinkMetadata()
        metadata.originalURL = url
        metadata.url = url
        metadata.title = title
        if let png, let image = UIImage(data: png) {
            metadata.imageProvider = NSItemProvider(object: image)
        }
        return metadata
    }
}

final class ShareSession: @unchecked Sendable {
    private let lock = NSLock()
    private var lastRoute: ShareRoute?

    func setRoute(_ route: ShareRoute) {
        lock.lock()
        lastRoute = route
        lock.unlock()
    }

    func route() -> ShareRoute? {
        lock.lock()
        defer { lock.unlock() }
        return lastRoute
    }
}

@MainActor
final class ShareImageItemSource: NSObject, UIActivityItemSource {
    private let payload: SharePayload
    private let config: ShareLinkConfig
    private let session: ShareSession
    private let placeholder: URL?

    init(payload: SharePayload, config: ShareLinkConfig, session: ShareSession) {
        self.payload = payload
        self.config = config
        self.session = session
        self.placeholder = ShareLinkBuilder(config: config).sharedURL(path: payload.path, destination: .other)
        super.init()
    }

    nonisolated func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        let text: String = MainActor.assumeIsolated {
            self.placeholder?.absoluteString ?? " "
        }
        return text
    }

    nonisolated func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        let value: ActivityItemValue = MainActor.assumeIsolated {
            self.imageItem(for: activityType?.rawValue)
        }
        return value.object
    }

    nonisolated func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let parts: LinkPreviewParts? = MainActor.assumeIsolated {
            self.linkPreviewParts()
        }
        return parts?.metadata()
    }

    private func imageItem(for activityType: String?) -> ActivityItemValue {
        let built = builtItem(for: activityType)
        if built.route.format == .verticalClip, let clipURL = built.clipURL {
            return .url(clipURL)
        }
        guard built.route.format != .richLink, let data = built.imageData else {
            return .none
        }
        return .png(data)
    }

    private func linkPreviewParts() -> LinkPreviewParts? {
        let built = builtItem(for: UIActivity.ActivityType.message.rawValue)
        guard built.usesLinkMetadata, let url = built.url else { return nil }
        return LinkPreviewParts(url: url, title: built.title, png: built.imageData)
    }

    private func builtItem(for activityType: String?) -> ShareBuiltItem {
        let destination = ShareRouter.destination(forActivityType: activityType)
        let built = ShareItemBuilder.build(payload: payload, config: config, destination: destination)
        session.setRoute(built.route)
        return built
    }
}

@MainActor
final class ShareTextItemSource: NSObject, UIActivityItemSource {
    private let payload: SharePayload
    private let config: ShareLinkConfig
    private let session: ShareSession

    init(payload: SharePayload, config: ShareLinkConfig, session: ShareSession) {
        self.payload = payload
        self.config = config
        self.session = session
        super.init()
    }

    nonisolated func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        " "
    }

    nonisolated func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        let value: ActivityItemValue = MainActor.assumeIsolated {
            self.textItem(for: activityType?.rawValue)
        }
        return value.object
    }

    private func textItem(for activityType: String?) -> ActivityItemValue {
        let destination = ShareRouter.destination(forActivityType: activityType)
        let built = ShareItemBuilder.build(payload: payload, config: config, destination: destination)
        session.setRoute(built.route)
        if built.route.format == .richLink, let url = built.url {
            return .url(url)
        }
        if let text = built.text {
            return .text(text)
        }
        return .none
    }

    nonisolated func activityViewController(
        _ activityViewController: UIActivityViewController,
        subjectForActivityType activityType: UIActivity.ActivityType?
    ) -> String {
        MainActor.assumeIsolated { payload.title }
    }
}

enum StoriesService {
    case instagram
    case facebook

    var activityType: String {
        switch self {
        case .instagram: ShareRouter.instagramStoriesActivity
        case .facebook: ShareRouter.facebookStoriesActivity
        }
    }

    var scheme: String {
        switch self {
        case .instagram: "instagram-stories"
        case .facebook: "facebook-stories"
        }
    }

    var imageKey: String {
        switch self {
        case .instagram: "com.instagram.sharedSticker.backgroundImage"
        case .facebook: "com.facebook.sharedSticker.backgroundImage"
        }
    }

    var videoKey: String {
        switch self {
        case .instagram: "com.instagram.sharedSticker.backgroundVideo"
        case .facebook: "com.facebook.sharedSticker.backgroundVideo"
        }
    }

    var linkKey: String {
        switch self {
        case .instagram: "com.instagram.sharedSticker.contentURL"
        case .facebook: "com.facebook.sharedSticker.contentURL"
        }
    }

    var probe: String { "\(scheme)://share" }
}

/// Stories handoff. Hidden unless the app passed a Meta app id and the Stories app is installed.
@MainActor
final class StoriesShareActivity: UIActivity {
    private let service: StoriesService
    private let title: String
    private let facebookAppID: String
    private let background: () -> Data?
    private let video: () -> URL?
    private let link: () -> URL?
    private let altText: String

    init(
        service: StoriesService,
        title: String,
        facebookAppID: String,
        background: @escaping () -> Data?,
        video: @escaping () -> URL?,
        link: @escaping () -> URL?,
        altText: String
    ) {
        self.service = service
        self.title = title
        self.facebookAppID = facebookAppID
        self.background = background
        self.video = video
        self.link = link
        self.altText = altText
        super.init()
    }

    nonisolated override var activityTitle: String? {
        MainActor.assumeIsolated { title }
    }

    nonisolated override var activityType: UIActivity.ActivityType? {
        MainActor.assumeIsolated { UIActivity.ActivityType(service.activityType) }
    }

    nonisolated override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        MainActor.assumeIsolated {
            let installed = Self.canOpen(service.probe)
            switch service {
            case .instagram:
                return ShareActivityAvailability.offersInstagramStories(facebookAppID: facebookAppID, canOpenStories: installed)
            case .facebook:
                return ShareActivityAvailability.offersFacebookStories(facebookAppID: facebookAppID, canOpenStories: installed)
            }
        }
    }

    nonisolated override func perform() {
        MainActor.assumeIsolated {
            var item: [String: Any] = [:]
            if let videoURL = video(), let data = try? Data(contentsOf: videoURL), data.count <= 20_000_000 {
                item[service.videoKey] = data
            } else if let data = background() {
                item[service.imageKey] = ShareImageEncoding.pngDataByEmbeddingAltText(in: data, altText: altText)
            }
            if let link = link() {
                item[service.linkKey] = link.absoluteString
            }
            guard !item.isEmpty,
                  let appID = facebookAppID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "\(service.scheme)://share?source_application=\(appID)") else {
                activityDidFinish(false)
                return
            }
            UIPasteboard.general.setItems([item], options: [
                .expirationDate: Date().addingTimeInterval(5 * 60),
            ])
            UIApplication.shared.open(url) { accepted in
                MainActor.assumeIsolated {
                    self.activityDidFinish(accepted)
                }
            }
        }
    }

    private static func canOpen(_ raw: String) -> Bool {
        guard let url = URL(string: raw) else { return false }
        return UIApplication.shared.canOpenURL(url)
    }
}

/// TikTok handoff: caption and link on the pasteboard, then open TikTok.
/// Attaching the clip inside TikTok's composer needs TikTok's Share Kit and a client key, which the kit does not ship.
@MainActor
final class TikTokShareActivity: UIActivity {
    private let title: String
    private let caption: () -> String
    private let image: () -> Data?
    private let video: () -> URL?
    private let altText: String

    init(
        title: String,
        caption: @escaping () -> String,
        image: @escaping () -> Data?,
        video: @escaping () -> URL?,
        altText: String
    ) {
        self.title = title
        self.caption = caption
        self.image = image
        self.video = video
        self.altText = altText
        super.init()
    }

    nonisolated override var activityTitle: String? {
        MainActor.assumeIsolated { title }
    }

    nonisolated override var activityType: UIActivity.ActivityType? {
        MainActor.assumeIsolated { UIActivity.ActivityType(ShareRouter.tiktokActivity) }
    }

    nonisolated override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        MainActor.assumeIsolated {
            let installed = Self.canOpen("tiktok://") || Self.canOpen("snssdk1233://")
            return ShareActivityAvailability.offersTikTok(canOpenTikTok: installed)
        }
    }

    nonisolated override func perform() {
        MainActor.assumeIsolated {
            var item: [String: Any] = [:]
            let line = caption()
            if !line.isEmpty {
                item["public.utf8-plain-text"] = line
            }
            if let videoURL = video(), let data = try? Data(contentsOf: videoURL), data.count <= 20_000_000 {
                item["public.mpeg-4"] = data
            } else if let data = image() {
                item["public.png"] = ShareImageEncoding.pngDataByEmbeddingAltText(in: data, altText: altText)
            }
            if !item.isEmpty {
                UIPasteboard.general.setItems([item], options: [
                    .expirationDate: Date().addingTimeInterval(5 * 60),
                ])
            }
            let url = URL(string: "tiktok://").flatMap { UIApplication.shared.canOpenURL($0) ? $0 : nil }
                ?? URL(string: "snssdk1233://")
            guard let url else {
                activityDidFinish(false)
                return
            }
            UIApplication.shared.open(url) { accepted in
                MainActor.assumeIsolated {
                    self.activityDidFinish(accepted)
                }
            }
        }
    }

    private static func canOpen(_ raw: String) -> Bool {
        guard let url = URL(string: raw) else { return false }
        return UIApplication.shared.canOpenURL(url)
    }
}
#endif
