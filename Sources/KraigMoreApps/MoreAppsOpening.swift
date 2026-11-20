import Foundation

@MainActor
enum MoreAppsOpening {
    /// Tries the universal link with no `canOpenURL` check. A failure, or no link, presents the in-app store on iOS.
    static func open(
        app: MoreApp,
        campaignToken: String,
        providerToken: String?,
        openUniversalLink: @MainActor (URL) async -> Bool,
        presentStore: @MainActor (MoreAppsStoreRequest) -> Void,
        openWeb: @MainActor (URL) -> Void,
        prefersInAppStore: Bool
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
        if prefersInAppStore {
            presentStore(request)
        } else {
            openWeb(request.webURL)
        }
    }
}
