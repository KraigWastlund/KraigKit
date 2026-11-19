import DeviceCheck
import Foundation
@preconcurrency import FirebaseAppCheck
@preconcurrency import FirebaseCore

/// A ready-made App Check factory. Debug builds and the simulator use the debug provider.
/// A release build on a device uses App Attest, and DeviceCheck when App Attest is unavailable.
/// The debug token is not read and is not logged.
public enum KraigAppCheck {
    public enum ProviderKind: String, Sendable, Equatable {
        case debug
        /// App Attest, then DeviceCheck on devices that do not support App Attest.
        case appAttestWithDeviceCheckFallback = "app-attest"
    }

    public static func providerKind(isDebugBuild: Bool, isSimulator: Bool) -> ProviderKind {
        (isDebugBuild || isSimulator) ? .debug : .appAttestWithDeviceCheckFallback
    }

    public static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    public static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    public static func makeFactory(
        isDebugBuild: Bool = KraigAppCheck.isDebugBuild,
        isSimulator: Bool = KraigAppCheck.isSimulator
    ) -> any AppCheckProviderFactory {
        switch providerKind(isDebugBuild: isDebugBuild, isSimulator: isSimulator) {
        case .debug:
            KraigDebugAppCheckFactory()
        case .appAttestWithDeviceCheckFallback:
            KraigAppAttestAppCheckFactory()
        }
    }

    /// Call before `FirebaseApp.configure()`. ``FirebaseBootstrap`` does this when `useKraigAppCheck` is true.
    public static func installDefaultFactory(
        isDebugBuild: Bool = KraigAppCheck.isDebugBuild,
        isSimulator: Bool = KraigAppCheck.isSimulator
    ) {
        AppCheck.setAppCheckProviderFactory(makeFactory(isDebugBuild: isDebugBuild, isSimulator: isSimulator))
    }
}

public final class KraigDebugAppCheckFactory: NSObject, AppCheckProviderFactory {
    public override init() {
        super.init()
    }

    public func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        AppCheckDebugProvider(app: app)
    }
}

public final class KraigAppAttestAppCheckFactory: NSObject, AppCheckProviderFactory {
    public override init() {
        super.init()
    }

    public func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        if DCAppAttestService.shared.isSupported, let provider = AppAttestProvider(app: app) {
            return provider
        }
        return DeviceCheckProvider(app: app)
    }
}
