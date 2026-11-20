import Foundation

@MainActor
enum MoreAppsOpening {
    static let defaultPresentation = MoreAppsPresentation.appStoreApp

    /// Tries the universal link first. Otherwise opens the App Store app, or the in-app sheet when asked.
    static func open(
        app: MoreApp,
        campaignToken: String,
        providerToken: String?,
        openUniversalLink: @MainActor (URL) async -> Bool,
        presentStore: @MainActor (MoreAppsStoreRequest) -> Void,
        openWeb: @MainActor (URL) -> Void,
        presentation: MoreAppsPresentation = defaultPresentation
    ) async {
        if let link = app.universalLink {
            if await openUniversalLink(link) {
                return
            }
        }
        guard let request = MoreAppsStoreRequest.make(
            appStoreID: app.appStoreID,
            campaignToken: campaignToken,
            providerToken: providerToken
        ) else {
            return
        }
        switch presentation {
        case .appStoreApp:
            openWeb(request.webURL)
        case .storeSheet:
            presentStore(request)
        }
    }
}
