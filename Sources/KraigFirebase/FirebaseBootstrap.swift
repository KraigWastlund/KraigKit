import Foundation
import KraigLogging
@preconcurrency import FirebaseCore

/// The Firebase calls ``FirebaseBootstrap`` needs. Tests pass a stand-in.
/// The live client is internal and is the one that calls `FirebaseApp.configure()`.
@MainActor
public protocol FirebaseConfiguring: AnyObject {
    var isConfigured: Bool { get }
    func configure()
}

@MainActor
final class LiveFirebaseConfiguring: FirebaseConfiguring {
    var isConfigured: Bool {
        FirebaseApp.app() != nil
    }

    func configure() {
        FirebaseApp.configure()
    }
}

/// Configures Firebase when `GoogleService-Info.plist` is in the bundle, and never twice.
///
/// The app installs its App Check provider factory in `installAppCheckProvider`. Pass
/// `useKraigAppCheck: true` to install ``KraigAppCheck`` when that closure is nil. The chosen
/// closure runs only on the path that is about to configure, and it runs before `FirebaseApp.configure()`.
///
/// Apply the Crashlytics collection policy after this returns. A policy set earlier is held until Firebase is configured.
@MainActor
public enum FirebaseBootstrap {
    public static let plistResourceName = "GoogleService-Info"

    /// True when `GoogleService-Info.plist` is in `bundle`. The plist is not opened and nothing in it is logged.
    public static func hasConfiguration(bundle: Bundle = .main) -> Bool {
        bundle.url(forResource: plistResourceName, withExtension: "plist") != nil
    }

    /// Configures Firebase for `bundle` when the plist is present and Firebase is not already configured.
    /// Returns true when Firebase is configured after the call, including when it was already configured.
    @discardableResult
    public static func configureIfPossible(
        bundle: Bundle = .main,
        installAppCheckProvider: (@MainActor () -> Void)? = nil,
        useKraigAppCheck: Bool = false,
        log: Log? = nil
    ) -> Bool {
        configureIfPossible(
            hasConfiguration: hasConfiguration(bundle: bundle),
            client: LiveFirebaseConfiguring(),
            installAppCheckProvider: resolvedAppCheckInstaller(
                custom: installAppCheckProvider,
                useKraigAppCheck: useKraigAppCheck
            ),
            log: log
        )
    }

    /// The app's closure wins. Otherwise `useKraigAppCheck` installs ``KraigAppCheck`` before configure.
    static func resolvedAppCheckInstaller(
        custom: (@MainActor () -> Void)?,
        useKraigAppCheck: Bool,
        installDefault: @escaping @MainActor () -> Void = { KraigAppCheck.installDefaultFactory() }
    ) -> (@MainActor () -> Void)? {
        if let custom { return custom }
        guard useKraigAppCheck else { return nil }
        return installDefault
    }

    /// Same decision as the bundle method, with the plist check and the Firebase client injected.
    /// Tests use this so they do not start a real Firebase app.
    @discardableResult
    public static func configureIfPossible(
        hasConfiguration: Bool,
        client: any FirebaseConfiguring,
        installAppCheckProvider: (@MainActor () -> Void)? = nil,
        log: Log? = nil
    ) -> Bool {
        if client.isConfigured {
            log?.info("firebase configure skipped already-configured", category: "firebase")
            FirebaseConfiguredHook.notify()
            return true
        }
        guard hasConfiguration else {
            log?.info("firebase configure skipped missing-plist", category: "firebase")
            return false
        }
        let installedAppCheck = installAppCheckProvider != nil
        installAppCheckProvider?()
        client.configure()
        FirebaseConfiguredHook.notify()
        log?.info("firebase configured app-check \(installedAppCheck)", category: "firebase")
        return true
    }
}
