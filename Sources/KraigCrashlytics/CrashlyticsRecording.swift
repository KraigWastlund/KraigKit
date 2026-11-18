/// A custom Crashlytics value. Strings are scanned before they are stored.
public enum CrashlyticsValue: Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
}

/// A non-fatal the sink can record without exposing Firebase types to tests.
public struct CrashlyticsNonFatal: Sendable, Equatable {
    public let domain: String
    public let code: Int
    public let message: String
    /// Already-redacted string context. Do not put emails, names, or tokens here.
    public let userInfo: [String: String]

    public init(domain: String, code: Int, message: String, userInfo: [String: String] = [:]) {
        self.domain = domain
        self.code = code
        self.message = message
        self.userInfo = userInfo
    }
}

/// The Crashlytics operations ``CrashlyticsSink`` needs.
///
/// The live client talks to Firebase. Tests and app previews pass a stand-in.
/// The kit does not call `FirebaseApp.configure()`.
public protocol CrashlyticsRecording: Sendable {
    func log(_ message: String)
    func record(nonFatal: CrashlyticsNonFatal)
    func setUserID(_ userID: String?)
    func setCustomValue(_ value: CrashlyticsValue?, forKey key: String)
    func setCollectionEnabled(_ enabled: Bool)
    /// False until `FirebaseApp.configure()` has run. A collection change before that is dropped by Crashlytics.
    var acceptsCollectionChanges: Bool { get }
}

extension CrashlyticsRecording {
    public var acceptsCollectionChanges: Bool { true }
}
