import Foundation

/// Decides whether Crashlytics collection should be on.
///
/// Collection is off for a Debug build, a test process, or an app opt-out.
/// The app passes the opt-out; the kit does not read user defaults.
public enum CrashlyticsCollection {
    /// Info.plist key. Set it to false so the first launch does not send a report.
    /// Call ``CrashlyticsSink/applyCollectionPolicy(userOptOut:isDebug:isRunningTests:log:)``
    /// after `FirebaseApp.configure()`. Firebase applies `setCrashlyticsCollectionEnabled` on the next launch.
    public static let infoPlistKey = "FirebaseCrashlyticsCollectionEnabled"

    /// True when this package was compiled with `DEBUG`, which Xcode does for a Debug app build.
    public static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// True when this process looks like a unit test, UI test, or Swift Testing run.
    public static var isRunningUnderTests: Bool {
        isRunningUnderTests(
            environment: ProcessInfo.processInfo.environment,
            arguments: ProcessInfo.processInfo.arguments,
            xcTestLoaded: NSClassFromString("XCTestCase") != nil
        )
    }

    public static func isRunningUnderTests(
        environment: [String: String],
        arguments: [String],
        xcTestLoaded: Bool
    ) -> Bool {
        if xcTestLoaded {
            return true
        }
        if environment.keys.contains(where: isTestEnvironmentKey) {
            return true
        }
        if arguments.contains(where: isTestArgument) {
            return true
        }
        return false
    }

    /// Collection stays on only when every gate is clear.
    public static func shouldEnableCollection(
        isDebug: Bool,
        isRunningTests: Bool,
        userOptOut: Bool
    ) -> Bool {
        !isDebug && !isRunningTests && !userOptOut
    }

    private static func isTestEnvironmentKey(_ key: String) -> Bool {
        if key.range(of: "XCTest", options: [.caseInsensitive]) != nil {
            return true
        }
        if key.hasPrefix("XCInject") {
            return true
        }
        switch key {
        case "SWIFT_TESTING", "SWT_TESTING", "SWIFT_TESTING_ENABLED":
            return true
        default:
            return false
        }
    }

    private static func isTestArgument(_ argument: String) -> Bool {
        argument.contains("XCTest") || argument.hasSuffix(".xctest")
    }
}
