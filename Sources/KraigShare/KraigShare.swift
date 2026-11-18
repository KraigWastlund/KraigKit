import Foundation
import KraigLogging
#if os(iOS)
import UIKit
#endif

/// Presents the system share sheet and routes each destination to the format the app prepared.
///
/// Create one with the app's universal-link host, App Store id, and optional provider token.
/// ``share(image:title:caption:path:)`` always attaches the smart link. The image closure is
/// not called until a destination needs the card.
@MainActor
public final class KraigShare {
    public let config: ShareLinkConfig
    public let externalApps: ShareExternalApps
    public var activityTitles: ShareActivityTitles
    private let log: Log?

    public init(
        config: ShareLinkConfig,
        externalApps: ShareExternalApps = ShareExternalApps(),
        activityTitles: ShareActivityTitles = ShareActivityTitles(),
        log: Log? = nil
    ) {
        self.config = config
        self.externalApps = externalApps
        self.activityTitles = activityTitles
        self.log = log
    }

    #if os(iOS)
    /// Shares one prepared image. `image` is read only if the chosen destination needs the card.
    public func share(
        image: @autoclosure @escaping () -> Data?,
        title: String,
        caption: String,
        path: String,
        altText: String = "",
        verticalImage: (() -> Data?)? = nil,
        verticalClip: (() -> URL?)? = nil,
        file: ShareFile? = nil,
        anchor: ShareAnchor = ShareAnchor(),
        campaign: ShareCampaign = .perDestination()
    ) {
        let card = image
        let payload = SharePayload(
            title: title,
            caption: caption,
            path: path,
            altText: altText,
            cardImage: { card() },
            verticalImage: verticalImage ?? { nil },
            verticalClip: verticalClip ?? { nil },
            file: file,
            campaign: campaign
        )
        share(payload: payload, anchor: anchor)
    }

    public func share(
        image: @autoclosure @escaping () -> UIImage?,
        title: String,
        caption: String,
        path: String,
        altText: String = "",
        verticalImage: (() -> UIImage?)? = nil,
        verticalClip: (() -> URL?)? = nil,
        file: ShareFile? = nil,
        anchor: ShareAnchor = ShareAnchor(),
        campaign: ShareCampaign = .perDestination()
    ) {
        let card = image
        share(
            image: card()?.pngData(),
            title: title,
            caption: caption,
            path: path,
            altText: altText,
            verticalImage: verticalImage.map { provider in { provider()?.pngData() } },
            verticalClip: verticalClip,
            file: file,
            anchor: anchor,
            campaign: campaign
        )
    }

    public func share(payload: SharePayload, anchor: ShareAnchor = ShareAnchor()) {
        guard let presenter = topPresenter() else { return }
        let controller = makeActivityController(payload: payload, anchor: anchor)
        presenter.present(controller, animated: true)
    }

    public func makeActivityController(payload: SharePayload, anchor: ShareAnchor = ShareAnchor()) -> UIActivityViewController {
        let session = ShareSession()
        let imageSource = ShareImageItemSource(payload: payload, config: config, session: session)
        let textSource = ShareTextItemSource(payload: payload, config: config, session: session)
        var activityItems: [Any] = [imageSource, textSource]
        if payload.file != nil {
            activityItems.append(ShareFileItemSource(payload: payload, config: config, session: session))
        }
        let controller = UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: applicationActivities(for: payload)
        )
        if let popover = controller.popoverPresentationController {
            if let item = anchor.barButtonItem {
                popover.barButtonItem = item
            } else {
                let view = anchor.sourceView ?? topPresenter()?.view
                popover.sourceView = view
                popover.sourceRect = anchor.sourceRect ?? view.map { CGRect(x: $0.bounds.midX, y: $0.bounds.midY, width: 1, height: 1) } ?? .zero
            }
        }
        let path = payload.path
        let config = self.config
        let log = self.log
        controller.completionWithItemsHandler = { activityType, completed, _, _ in
            let destination = ShareRouter.destination(forActivityType: activityType?.rawValue)
            let format = session.route()?.format ?? ShareRouter.route(for: destination, hasVerticalClip: false).format
            let line = ShareEventLog.line(
                completed: completed,
                destination: destination,
                format: format,
                activityType: activityType?.rawValue
            )
            Task { @MainActor in
                log?.info("\(line, privacy: .public)", category: "share")
                if completed, destination == .photos,
                   let url = ShareLinkBuilder(config: config).sharedURL(path: path, destination: destination) {
                    UIPasteboard.general.string = url.absoluteString
                }
            }
        }
        return controller
    }

    private func applicationActivities(for payload: SharePayload) -> [UIActivity] {
        guard let facebookAppID = externalApps.facebookAppID,
              !facebookAppID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [tiktokActivity(for: payload)]
        }
        let link = { ShareLinkBuilder(config: self.config).sharedURL(path: payload.path, destination: .instagramStories) }
        let facebookLink = { ShareLinkBuilder(config: self.config).sharedURL(path: payload.path, destination: .facebookStories) }
        let background = { payload.verticalImage() ?? payload.cardImage() }
        let video = { payload.verticalClip() }
        return [
            StoriesShareActivity(
                service: .instagram,
                title: activityTitles.instagramStory,
                facebookAppID: facebookAppID,
                background: background,
                video: video,
                link: link,
                altText: payload.altText
            ),
            StoriesShareActivity(
                service: .facebook,
                title: activityTitles.facebookStory,
                facebookAppID: facebookAppID,
                background: background,
                video: video,
                link: facebookLink,
                altText: payload.altText
            ),
            tiktokActivity(for: payload),
        ]
    }

    private func tiktokActivity(for payload: SharePayload) -> UIActivity {
        TikTokShareActivity(
            title: activityTitles.tiktok,
            caption: {
                ShareLinkBuilder(config: self.config).textFallback(
                    caption: payload.caption,
                    path: payload.path,
                    destination: .tiktok
                )
            },
            image: { payload.verticalImage() ?? payload.cardImage() },
            video: { payload.verticalClip() },
            altText: payload.altText
        )
    }

    private func topPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let root = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        return Self.deepest(root)
    }

    private static func deepest(_ controller: UIViewController?) -> UIViewController? {
        if let presented = controller?.presentedViewController {
            return deepest(presented)
        }
        if let navigation = controller as? UINavigationController {
            return deepest(navigation.visibleViewController) ?? navigation
        }
        if let tab = controller as? UITabBarController {
            return deepest(tab.selectedViewController) ?? tab
        }
        return controller
    }
    #endif
}

#if os(iOS)
import SwiftUI

extension View {
    /// Presents the share sheet while `isPresented` is true. `payload` is read when the sheet opens.
    public func kraigShareSheet(isPresented: Binding<Bool>, payload: SharePayload?, share: KraigShare) -> some View {
        background(
            ShareSheetBridge(isPresented: isPresented, payload: payload, share: share)
        )
    }
}

private struct ShareSheetBridge: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let payload: SharePayload?
    let share: KraigShare

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        if isPresented, controller.presentedViewController == nil, let payload {
            let activity = share.makeActivityController(payload: payload)
            let previous = activity.completionWithItemsHandler
            activity.completionWithItemsHandler = { type, completed, items, error in
                previous?(type, completed, items, error)
                Task { @MainActor in
                    isPresented = false
                }
            }
            controller.present(activity, animated: true)
        } else if !isPresented, controller.presentedViewController != nil {
            controller.dismiss(animated: true)
        }
    }
}
#endif
