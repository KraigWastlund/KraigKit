import Foundation
#if os(iOS)
import StoreKit
import UIKit
import SwiftUI

@MainActor
enum MoreAppsSystemOpen {
    static let prefersInAppStore = true

    static func openUniversalLink(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { success in
                continuation.resume(returning: success)
            }
        }
    }
}

@MainActor
enum MoreAppsScenes {
    static func foregroundScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    static func topViewController() -> UIViewController? {
        guard let scene = foregroundScene() else { return nil }
        let window = scene.windows.first { $0.isKeyWindow } ?? scene.windows.first
        guard let root = window?.rootViewController else { return nil }
        return top(from: root)
    }

    static func top(from controller: UIViewController) -> UIViewController {
        var current = controller
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}

extension MoreAppsStoreRequest {
    func productParameters() -> [String: Any] {
        var parameters: [String: Any] = [
            SKStoreProductParameterITunesItemIdentifier: appStoreID,
            SKStoreProductParameterCampaignToken: campaignToken,
        ]
        if let providerToken, !providerToken.isEmpty {
            parameters[SKStoreProductParameterProviderToken] = providerToken
        }
        return parameters
    }
}

@MainActor
enum MoreAppsOverlayPresenter {
    private static var current: SKOverlay?
    private static let delegate = OverlayDismissDelegate()
    static var onUserDismiss: (@MainActor () -> Void)?

    static func present(app: MoreApp, campaignToken: String, providerToken: String?) {
        guard let scene = MoreAppsScenes.foregroundScene() else { return }
        guard let request = MoreAppsStoreRequest.make(
            appStoreID: app.appStoreID,
            campaignToken: campaignToken,
            providerToken: providerToken
        ) else {
            return
        }
        let configuration = SKOverlay.AppConfiguration(appIdentifier: request.appStoreID, position: .bottom)
        configuration.campaignToken = request.campaignToken
        if let provider = request.providerToken, !provider.isEmpty {
            configuration.providerToken = provider
        }
        delegate.onDismiss = {
            let finish = onUserDismiss
            onUserDismiss = nil
            finish?()
        }
        let overlay = SKOverlay(configuration: configuration)
        overlay.delegate = delegate
        current = overlay
        overlay.present(in: scene)
    }

    static func dismiss() {
        guard let scene = MoreAppsScenes.foregroundScene() else {
            current = nil
            return
        }
        SKOverlay.dismiss(in: scene)
        current = nil
    }
}

@MainActor
private final class OverlayDismissDelegate: NSObject, @preconcurrency SKOverlayDelegate {
    var onDismiss: @MainActor () -> Void = {}

    func storeOverlayDidFinishDismissal(_ overlay: SKOverlay, transitionContext: SKOverlay.TransitionContext) {
        onDismiss()
    }
}

struct MoreAppsStoreHost: UIViewControllerRepresentable {
    @Binding var request: MoreAppsStoreRequest?

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.sync(request: request, attachedTo: controller)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(request: $request)
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency SKStoreProductViewControllerDelegate {
        var request: Binding<MoreAppsStoreRequest?>
        private var presentedID: String?

        init(request: Binding<MoreAppsStoreRequest?>) {
            self.request = request
        }

        func sync(request: MoreAppsStoreRequest?, attachedTo controller: UIViewController) {
            guard let request else {
                presentedID = nil
                return
            }
            guard presentedID != request.appStoreID else { return }
            let presenter = host(controller)
            guard presenter.presentedViewController == nil else { return }
            presentedID = request.appStoreID
            let store = SKStoreProductViewController()
            store.delegate = self
            store.loadProduct(withParameters: request.productParameters())
            presenter.present(store, animated: true)
        }

        func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
            presentedID = nil
            request.wrappedValue = nil
            viewController.dismiss(animated: true)
        }

        private func host(_ controller: UIViewController) -> UIViewController {
            if controller.view.window != nil {
                return MoreAppsScenes.top(from: controller)
            }
            if let top = MoreAppsScenes.topViewController() {
                return top
            }
            return controller
        }
    }
}
#else
@MainActor
enum MoreAppsSystemOpen {
    static let prefersInAppStore = false

    static func openUniversalLink(_ url: URL) async -> Bool {
        _ = url
        return false
    }
}
#endif
