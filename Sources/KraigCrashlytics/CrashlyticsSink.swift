import Foundation
import KraigLogging

/// Forwards log lines and recorded errors to Crashlytics.
///
/// Breadcrumbs are sent for ``minimumBreadcrumbLevel`` and above (info by default).
/// ``record(_:)`` records a non-fatal. The sink does not call `FirebaseApp.configure()`.
public struct CrashlyticsSink: LogSink, Sendable {
    private final class PolicyGate: @unchecked Sendable {
        let client: any CrashlyticsRecording
        private let lock = NSLock()
        private var pendingEnabled: Bool?

        init(client: any CrashlyticsRecording) {
            self.client = client
            FirebaseConfiguredHook.addHandler { [weak self] in
                self?.applyPending()
            }
        }

        func apply(enabled: Bool, log: Log?) {
            if client.acceptsCollectionChanges {
                lock.lock()
                pendingEnabled = nil
                lock.unlock()
                client.setCollectionEnabled(enabled)
                return
            }
            lock.lock()
            pendingEnabled = enabled
            lock.unlock()
            log?.warning(
                "crashlytics collection policy deferred firebase-not-configured",
                category: "crashlytics"
            )
        }

        func applyPending() {
            lock.lock()
            let pending = pendingEnabled
            if client.acceptsCollectionChanges {
                pendingEnabled = nil
            }
            lock.unlock()
            guard let pending, client.acceptsCollectionChanges else { return }
            client.setCollectionEnabled(pending)
        }
    }

    private let gate: PolicyGate
    /// Lines below this level are not sent as breadcrumbs. Recorded errors are unaffected.
    public let minimumBreadcrumbLevel: LogLevel

    /// Uses the real Crashlytics client. Prefer this from the app.
    public init(minimumBreadcrumbLevel: LogLevel = .info) {
        self.init(client: LiveCrashlyticsClient(), minimumBreadcrumbLevel: minimumBreadcrumbLevel)
    }

    /// Uses a stand-in client. Tests use this so they do not start Crashlytics.
    public init(client: any CrashlyticsRecording, minimumBreadcrumbLevel: LogLevel = .info) {
        self.gate = PolicyGate(client: client)
        self.minimumBreadcrumbLevel = minimumBreadcrumbLevel
    }

    public func log(_ entry: LogEntry) {
        guard entry.level >= minimumBreadcrumbLevel else { return }
        let fileName = entry.fileID.split(separator: "/").last.map(String.init) ?? entry.fileID
        gate.client.log("[\(entry.level)] [\(entry.category)] \(fileName):\(entry.line) \(entry.message)")
    }

    public func record(_ error: LoggedError) {
        gate.client.record(
            nonFatal: CrashlyticsNonFatal(
                domain: error.domain,
                code: error.code,
                message: error.message,
                userInfo: [
                    "category": error.category,
                    "source": "\(error.fileID):\(error.line)",
                ]
            )
        )
    }

    /// Sets the Crashlytics user id. Pass a Firebase uid or an anonymous install id, or `nil` to clear it.
    /// The kit does not decide when someone is signed in, and it does not write this id into logs.
    public func setUserID(_ userID: String?) {
        gate.client.setUserID(userID)
    }

    /// Sets a custom key. String values are scanned for emails and secrets.
    /// Keys that name a person, address, phone, token, or password are stored as `<private>`.
    /// Pass `nil` to clear the key.
    public func setCustomValue(_ value: CrashlyticsValue?, forKey key: String) {
        gate.client.setCustomValue(CrashlyticsCustomValueSanitizer.sanitize(value, forKey: key), forKey: key)
    }

    /// Enables or disables collection directly. Prefer ``applyCollectionPolicy(userOptOut:isDebug:isRunningTests:log:)``.
    ///
    /// Call this after `FirebaseApp.configure()`. A change made before that is dropped by Crashlytics.
    public func setCollectionEnabled(_ enabled: Bool) {
        gate.client.setCollectionEnabled(enabled)
    }

    /// Turns collection off for Debug, tests, or an app opt-out. Otherwise turns it on.
    ///
    /// Call this after `FirebaseApp.configure()`. A call before that is held and applied when
    /// Firebase finishes configuring. Also set ``CrashlyticsCollection/infoPlistKey`` to false
    /// so a first launch does not send a report. Firebase applies the runtime flag on the
    /// following launch.
    public func applyCollectionPolicy(
        userOptOut: Bool,
        isDebug: Bool = CrashlyticsCollection.isDebugBuild,
        isRunningTests: Bool = CrashlyticsCollection.isRunningUnderTests,
        log: Log? = nil
    ) {
        let enabled = CrashlyticsCollection.shouldEnableCollection(
            isDebug: isDebug,
            isRunningTests: isRunningTests,
            userOptOut: userOptOut
        )
        gate.apply(enabled: enabled, log: log)
    }
}

enum CrashlyticsCustomValueSanitizer {
    static func sanitize(_ value: CrashlyticsValue?, forKey key: String) -> CrashlyticsValue? {
        guard let value else { return nil }
        if keyIsSensitive(key) {
            return .string(LogRedactor.privatePlaceholder)
        }
        guard case .string(let string) = value else { return value }
        return .string(LogRedactor.redact(string))
    }

    static func keyIsSensitive(_ key: String) -> Bool {
        let compact = String(key.lowercased().filter { $0.isLetter || $0.isNumber })
        if compact.contains("email") || compact.contains("password") || compact.contains("token") || compact.contains("secret") {
            return true
        }
        if sensitiveCompactKeys.contains(compact) {
            return true
        }
        return components(of: key).contains(where: sensitiveComponents.contains)
    }

    static func components(of key: String) -> [String] {
        var parts: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty {
                parts.append(current.lowercased())
                current = ""
            }
        }
        for scalar in key.unicodeScalars {
            if scalar == "_" || scalar == "-" || scalar == " " || scalar == "." {
                flush()
                continue
            }
            if CharacterSet.uppercaseLetters.contains(scalar), !current.isEmpty {
                flush()
            }
            current.unicodeScalars.append(scalar)
        }
        flush()
        return parts
    }

    private static let sensitiveComponents: Set<String> = [
        "email",
        "name",
        "username",
        "displayname",
        "fullname",
        "firstname",
        "lastname",
        "givenname",
        "surname",
        "screenname",
        "token",
        "secret",
        "password",
        "passwd",
        "pwd",
        "phone",
        "address",
        "apikey",
        "authorization",
        "credential",
        "credentials",
    ]

    private static let sensitiveCompactKeys: Set<String> = [
        "email",
        "name",
        "username",
        "displayname",
        "fullname",
        "firstname",
        "lastname",
        "givenname",
        "surname",
        "screenname",
        "phone",
        "address",
        "apikey",
        "authorization",
        "credential",
        "credentials",
    ]
}
