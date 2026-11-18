import Foundation
import os

/// Runs work after ``FirebaseBootstrap`` has configured Firebase.
///
/// `KraigCrashlytics` uses this to apply a collection policy that was requested
/// before Firebase existed. The policy is ignored by Crashlytics until then.
public enum FirebaseConfiguredHook: Sendable {
    private static let state = OSAllocatedUnfairLock(initialState: [@Sendable () -> Void]())

    public static func addHandler(_ handler: @escaping @Sendable () -> Void) {
        state.withLock { handlers in
            handlers.append(handler)
        }
    }

    public static func notify() {
        let handlers = state.withLock { $0 }
        for handler in handlers {
            handler()
        }
    }
}
