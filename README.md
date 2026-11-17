# KraigKit

Shared Swift package for Kraig's iOS apps. Phase 1 has two products:

| Product | Depends on | What it does |
| --- | --- | --- |
| `KraigLogging` | nothing (uses `os.Logger`) | Levels, categories, redaction, extra sinks, an in-memory recent-line buffer |
| `KraigCrashlytics` | `KraigLogging` and Firebase Crashlytics `13.1.1` or later | Forwards logs and non-fatals to Crashlytics |

The kit does not know about an app's screens, product identifiers, or appearance. It does not call `FirebaseApp.configure()`. That stays in the app (or a later Firebase product). `KraigCrashlytics` links the `FirebaseCrashlytics` product only. It does not depend on Firebase Analytics.

Targets compile in Swift 6 language mode. Apps can stay on Swift 5. Public types are `Sendable`, and the Crashlytics import is `@preconcurrency` so a Swift 5 app is not forced onto Swift 6. Deployment targets are iOS 17 and macOS 14. macOS is there so the package resolves on a Mac; the apps are iOS, and CI builds for the iOS Simulator.

## Add the package

Pin the remote package to exact version **0.1.0**.

The repository is private. The Xcode or CI account that resolves packages needs access to it.

In Xcode: File > Add Package Dependencies, enter `https://github.com/KraigWastlund/KraigKit`, set the rule to Exact Version `0.1.0`, and add `KraigLogging` and `KraigCrashlytics` to the app target.

In an app `Package.swift`:

```swift
.package(url: "https://github.com/KraigWastlund/KraigKit", exact: "0.1.0"),
```

```swift
.product(name: "KraigLogging", package: "KraigKit"),
.product(name: "KraigCrashlytics", package: "KraigKit"),
```

In XcodeGen `project.yml`:

```yaml
packages:
  KraigKit:
    url: https://github.com/KraigWastlund/KraigKit
    exactVersion: 0.1.0

targets:
  App:
    dependencies:
      - package: KraigKit
        product: KraigLogging
      - package: KraigKit
        product: KraigCrashlytics
```

`firebase-ios-sdk` comes in through `KraigCrashlytics`. Do not add `FirebaseAnalytics`.

## Wire Log and Crashlytics

```swift
import Foundation
import KraigLogging
import KraigCrashlytics

enum AppLogging {
    static let crashlytics = CrashlyticsSink()
    static let log = Log(
        subsystem: Bundle.main.bundleIdentifier ?? "app",
        minimumLevel: {
            #if DEBUG
            LogLevel.debug
            #else
            LogLevel.info
            #endif
        }(),
        recentEntryLimit: 200,
        sinks: [crashlytics]
    )

    static func start(userOptOut: Bool) {
        // Do this before FirebaseApp.configure(). This package never calls configure.
        crashlytics.applyCollectionPolicy(userOptOut: userOptOut)
    }
}
```

`Log` is not `@MainActor`. Call it from any thread.

```swift
AppLogging.log.info("launch", category: "lifecycle")
AppLogging.log.info(
    "finished id \(levelID, privacy: .public) moves \(moves)",
    category: "session"
)
AppLogging.log.info("title \(Redacted(title))", category: "session")
AppLogging.log.record(error: error, category: "persistence", message: "save failed")

AppLogging.crashlytics.setUserID(userID) // Firebase uid, or an anonymous install id, or nil
AppLogging.crashlytics.setCustomValue(.string("Home"), forKey: "screen")
AppLogging.crashlytics.setCustomValue(.bool(isSignedIn), forKey: "signed_in")

let recent = AppLogging.log.recentEntries // already redacted, oldest first
```

Categories are strings the app chooses (`"lifecycle"`, `"network"`, `"persistence"`, and so on). The kit does not define product categories.

`setUserID` does not copy the id into log lines. The kit does not generate an install id and does not decide when someone is signed in. Pass `nil` to clear the id.

## dSYM upload

Symbol upload belongs to the app target, not this package. Add a Run Script build phase that skips Debug, tests, and the simulator, then runs the Firebase script from the Swift package checkout:

```bash
if [ "${CONFIGURATION}" != "Release" ] || [ "${PLATFORM_NAME}" != "iphoneos" ]; then
  echo "note: Skipping Crashlytics dSYM upload (${CONFIGURATION}, ${PLATFORM_NAME})"
  exit 0
fi
if [ "${ENABLE_TESTABILITY}" = "YES" ]; then
  echo "note: Skipping Crashlytics dSYM upload for a testable build"
  exit 0
fi

"${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
```

That resolves the Swift package checkout next to the `Build` directory. Confirm the path after the first resolve. Set the Release configuration's Debug Information Format to `DWARF with dSYM File`.

Typical input files for that phase:

```text
${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}
${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Info.plist
${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${PRODUCT_NAME}
${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GoogleService-Info.plist
${TARGET_BUILD_DIR}/${EXECUTABLE_PATH}
```

`GoogleService-Info.plist` stays in the app. Do not commit it, or any key from it, into KraigKit.

## Privacy

String interpolation is private by default. A name or anything the user typed stays out of the log unless the call site marks that value `privacy: .public` or passes a number or a boolean. Do not mark names, display names, or user-typed text as public.

`privacy: .public` still strips:

- email addresses, replaced with `<redacted-email>`
- tokens and key-like secrets (JWTs, bearer tokens, `key=` / `token=` / `password=` values, query secrets, long hex and base64 blobs), replaced with `<redacted-secret>`
- private-key blocks

`privacy: .private` and `privacy: .redacted`, and `Redacted(_:)`, replace the whole value with `<private>`. The original is not stored.

`record(error:)` keeps the domain and code, redacts the message, and drops the original `userInfo`. Prefer an explicit message (`"save failed"`) when the system's description might contain a name. Emails and secrets in that description are stripped; a bare name in a description is not detectable, so pass your own message.

Custom Crashlytics strings are scanned the same way. A key whose name looks like an email, name, phone, address, token, secret, or password is stored as `<private>` no matter what the value was. Use non-personal keys such as `screen`, `level_id`, and `signed_in`.

Lines below `minimumLevel` are dropped before the message is built, and they do not reach sinks or the ring buffer. `record(error:)` always forwards to sinks and always enters the ring buffer. Its console line and Crashlytics breadcrumb still follow `minimumLevel`. `CrashlyticsSink` sends breadcrumbs for info and above, so a debug minimum level does not put debug lines in Crashlytics.

The ring buffer keeps the newest `recentEntryLimit` lines (default 200; `0` turns it off), oldest first. It is in memory only. The kit does not persist it or upload it. `clearRecentEntries()` drops it after a future feedback screen has copied it.

### What Crashlytics receives when collection is on

- Crash reports, from the Crashlytics SDK
- Breadcrumbs: redacted info, warning, error, and fault lines, plus category and call site file name and line
- Non-fatals: domain, code, redacted message, category, and `Module/File.swift:line`
- Custom keys the app sets, after the scan above
- The optional user id the app passed

### What is not sent

- Emails, tokens, keys, or secrets
- Names and user-typed text, unless a caller wrongly marks them public
- The original error `userInfo`
- The in-memory ring buffer

### When collection is off

`applyCollectionPolicy(userOptOut:)` disables collection when any of these is true:

- the package was compiled with `DEBUG` (Xcode does this for a Debug app build)
- the process looks like a unit test, UI test, or Swift Testing run
- the app passes `userOptOut: true`

Also set `FirebaseCrashlyticsCollectionEnabled` (`CrashlyticsCollection.infoPlistKey`) to `NO` in the app's Info.plist. Firebase applies `setCrashlyticsCollectionEnabled` on the next launch, so the plist value is what keeps the first launch from sending. Call `applyCollectionPolicy` before `FirebaseApp.configure()`.

The app owner updates App Store Connect privacy answers (Crash Data and Diagnostics). This package does not.

## Public API

`KraigLogging`

- `Log` — `init(subsystem:minimumLevel:recentEntryLimit:sinks:now:)`, `debug` / `info` / `warning` / `error` / `fault` / `log`, `record(error:category:)` and `record(error:category:message:)`, `minimumLevel`, `recentEntries`, `clearRecentEntries()`, `addSink(_:)`
- `LogLevel` — `debug`, `info`, `warning`, `error`, `fault`
- `LogCategory` — string raw value, plus `general`
- `LogMessage` — string literal and interpolation (`privacy:` defaults to `.private`)
- `LogPrivacy` — `public`, `private`, `redacted`
- `Redacted`
- `LogRedactor` — `redact(_:)`, `render(_:privacy:)`
- `LogEntry`, `LoggedError`, `LogSink`

`KraigCrashlytics`

- `CrashlyticsSink` — `init()`, `init(client:minimumBreadcrumbLevel:)`, `log`, `record`, `setUserID(_:)`, `setCustomValue(_:forKey:)`, `setCollectionEnabled(_:)`, `applyCollectionPolicy(userOptOut:isDebug:isRunningTests:)`
- `CrashlyticsRecording` — stand-in for tests. The real client is internal.
- `CrashlyticsValue`, `CrashlyticsNonFatal`
- `CrashlyticsCollection` — `shouldEnableCollection(isDebug:isRunningTests:userOptOut:)`, `isDebugBuild`, `isRunningUnderTests`, `infoPlistKey`

## Tests

GitHub Actions runs `scripts/ios-simulator-tests.sh` on a `macos-15` runner and selects the newest Xcode 26 installed on that image. macOS 26 runners were being cancelled before a machine was assigned. The script builds for an available iPhone simulator and runs the test schemes, including a Swift 5 language-mode target that imports the public API.

On a Mac:

```bash
bash scripts/ios-simulator-tests.sh
```
