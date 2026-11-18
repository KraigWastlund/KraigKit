import Foundation
@preconcurrency import FirebaseCore
@preconcurrency import FirebaseCrashlytics

/// Talks to `FirebaseCrashlytics`. The app still calls `FirebaseApp.configure()`.
struct LiveCrashlyticsClient: CrashlyticsRecording {
    var acceptsCollectionChanges: Bool {
        FirebaseApp.app() != nil
    }

    func log(_ message: String) {
        Crashlytics.crashlytics().log(message)
    }

    func record(nonFatal: CrashlyticsNonFatal) {
        var userInfo: [String: Any] = [
            NSLocalizedDescriptionKey: nonFatal.message,
        ]
        for (key, value) in nonFatal.userInfo {
            userInfo[key] = value
        }
        let error = NSError(domain: nonFatal.domain, code: nonFatal.code, userInfo: userInfo)
        Crashlytics.crashlytics().record(error: error)
    }

    func setUserID(_ userID: String?) {
        Crashlytics.crashlytics().setUserID(userID)
    }

    func setCustomValue(_ value: CrashlyticsValue?, forKey key: String) {
        let crashlytics = Crashlytics.crashlytics()
        switch value {
        case nil:
            crashlytics.setCustomValue(nil as Any?, forKey: key)
        case .string(let string):
            crashlytics.setCustomValue(string, forKey: key)
        case .int(let int):
            crashlytics.setCustomValue(int, forKey: key)
        case .double(let double):
            crashlytics.setCustomValue(double, forKey: key)
        case .bool(let bool):
            crashlytics.setCustomValue(bool, forKey: key)
        }
    }

    func setCollectionEnabled(_ enabled: Bool) {
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(enabled)
    }
}
