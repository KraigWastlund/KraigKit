# KraigKit

Shared Swift package for Kraig's iOS apps.

Phase 1 tag **0.1.0** has two products:

| Product | Depends on | What it does |
| --- | --- | --- |
| `KraigLogging` | nothing (uses `os.Logger`) | Levels, categories, redaction, extra sinks, an in-memory recent-line buffer |
| `KraigCrashlytics` | `KraigLogging` and Firebase Crashlytics `13.1.1` or later | Forwards logs and non-fatals to Crashlytics |

Phase 2 adds six products and a Cloud Function. `KraigMoreApps` came after that. This change does not tag that release. Pin the tag Kraig cuts for it. Until then, 0.1.0 is the only tagged release, and it does not contain the phase 2 products.

| Product | Depends on | What it does |
| --- | --- | --- |
| `KraigStoreKit` | `KraigLogging` | StoreKit 2 purchases, restore, entitlements, and Apple offer-code redemption |
| `KraigFirebase` | `KraigLogging` and FirebaseCore `13.1.1` or later | Configures Firebase when the plist is present, and never twice |
| `KraigShare` | `KraigLogging` | Share sheet, smart links, and per-destination routing. The app draws the images |
| `KraigRating` | `KraigLogging` | Review prompt thresholds, version gate, cooldown, and suppression |
| `KraigWhatsNew` | nothing | Last-seen version tracking, plus a plain list the app can replace |
| `KraigFeedback` | `KraigLogging` and FirebaseFunctions `13.1.1` or later | Sends a message and redacted logs to the app's Firebase project |
| `KraigMoreApps` | `KraigShare` | Lists Kraig's other apps and opens them with a universal link or the in-app store |

The kit does not know about an app's product identifiers or brand appearance. `KraigCrashlytics` does not call `FirebaseApp.configure()`. `KraigFirebase` does, only when `GoogleService-Info.plist` is in the app bundle. `KraigCrashlytics` links the `FirebaseCrashlytics` product only. It does not depend on Firebase Analytics.

Targets compile in Swift 6 language mode. Apps can stay on Swift 5. Public types are `Sendable`, and the Firebase imports are `@preconcurrency` so a Swift 5 app is not forced onto Swift 6. Deployment targets are iOS 17 and macOS 14. macOS is there so the package resolves on a Mac; the apps are iOS, and CI builds for the iOS Simulator.

## Add the package

Pin phase 1 to exact version **0.1.0**. Pin phase 2 to the tag Kraig cuts for that release. Do not point an app at a moving branch.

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
        // Do this after FirebaseApp.configure(). This package never calls configure.
        // FirebaseBootstrap.configureIfPossible applies a policy that was requested too early.
        crashlytics.applyCollectionPolicy(userOptOut: userOptOut, log: log)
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

Also set `FirebaseCrashlyticsCollectionEnabled` (`CrashlyticsCollection.infoPlistKey`) to `NO` in the app's Info.plist. Firebase applies `setCrashlyticsCollectionEnabled` on the next launch, so the plist value is what keeps the first launch from sending. Call `applyCollectionPolicy` after `FirebaseApp.configure()`. A call before that is logged and held until Firebase is configured. Calling it earlier drops the flag inside Crashlytics.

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
- `FirebaseConfiguredHook` — `addHandler(_:)`, `notify()`. `FirebaseBootstrap` calls `notify()` after Firebase is configured so a Crashlytics policy requested too early can be applied.

`KraigCrashlytics`

- `CrashlyticsSink` — `init()`, `init(client:minimumBreadcrumbLevel:)`, `log`, `record`, `setUserID(_:)`, `setCustomValue(_:forKey:)`, `setCollectionEnabled(_:)`, `applyCollectionPolicy(userOptOut:isDebug:isRunningTests:log:)`. Call the policy after `FirebaseApp.configure()`.
- `CrashlyticsRecording` — stand-in for tests. The real client is internal.
- `CrashlyticsValue`, `CrashlyticsNonFatal`
- `CrashlyticsCollection` — `shouldEnableCollection(isDebug:isRunningTests:userOptOut:)`, `isDebugBuild`, `isRunningUnderTests`, `infoPlistKey`

`KraigStoreKit`

- `StoreProductInfo`, `StorePurchaseOutcome`, `StoreError`
- `StoreBackend` — `products(for:)`, `purchase(_:)`, `currentEntitlements()`, `sync()`, `observeTransactions(_:)`, `setUnverifiedHandler(_:)`, `presentOfferCodeRedemption()`
- `StoreTransactionUpdate`, `UnverifiedTransactionEvent`
- `StoreKitBackend`, `FakeStoreBackend`
- `View.offerCodeRedemption(isPresented:backend:onCompletion:)`

`KraigFirebase`

- `FirebaseBootstrap` — `plistResourceName`, `hasConfiguration(bundle:)`, `configureIfPossible(bundle:installAppCheckProvider:useKraigAppCheck:log:)`, and the same method with an injected `FirebaseConfiguring` client
- `KraigAppCheck`, `KraigDebugAppCheckFactory`, `KraigAppAttestAppCheckFactory`
- `FirebaseConfiguring`

`KraigShare`

- `KraigShare.share(image:title:caption:path:altText:verticalImage:verticalClip:anchor:)` and `share(payload:anchor:)`
- `ShareLinkConfig`, `ShareLinkBuilder`, `ShareDestination`, `ShareCampaign`, `ShareRouter`, `ShareRoute`
- `SharePayload`, `ShareFile`, `ShareItemBuilder`, `ShareBuiltItem`
- `ShareExternalApps`, `ShareActivityTitles`, `ShareActivityAvailability`, `ShareAnchor`
- `ShareImageRendering`, `ShareImageFooter`
- `View.kraigShareSheet(isPresented:payload:share:)`

`KraigRating`

- `RatingPolicy`, `RatingGate`, `RatingEligibility`, `RatingSuppression`, `RatingSnapshot`
- `RatingStateStoring`, `MemoryRatingStore`, `UserDefaultsRatingStore`
- `ReviewRequesting`, `SystemReviewRequester`, `ClosureReviewRequester`
- `View.kraigRatingPrompt(when:gate:)`

`KraigWhatsNew`

- `WhatsNewTracker`, `WhatsNewOccasion`, `WhatsNewVersion`, `WhatsNewItem`
- `WhatsNewVersionStoring`, `MemoryWhatsNewStore`, `UserDefaultsWhatsNewStore`
- `WhatsNewView`, `WhatsNewStyle`, `WhatsNewItem` (`symbolName`, `icon`, `iconColor`, `versionBadge`, header)

`KraigFeedback`

- `FeedbackSender`, `FeedbackFormView`, `FeedbackFormStatus`, `FeedbackFormStyle`, `FeedbackSentConfirmation`, `FeedbackAccessibility`
- `FeedbackAppCheckTokenProviding`, `FirebaseLimitedUseAppCheckToken`
- `FeedbackReport`, `FeedbackPayload`, `FeedbackDeviceInfo`, `FeedbackLogLine`, `FeedbackChannel`
- `FeedbackContext`, `FeedbackChannelDetector`, `FeedbackMessage`, `FeedbackRateLimit`
- `FeedbackTransport`, `CallableFeedbackTransport`, `FeedbackFailureDetail`
- `FeedbackError` — `emptyMessage`, `rateLimited`, `notConfigured`, `unavailable`, `appCheck`, `invalid`, `rejected`
- `FeedbackStateStoring`, `MemoryFeedbackStore`, `UserDefaultsFeedbackStore`

## KraigStoreKit

The app owns product ids, prices, and the store screen. The kit loads products, purchases, restores, and reads entitlements.

```swift
let store = StoreKitBackend(log: log)
let products = try await store.products(for: productIDs)
let outcome = try await store.purchase(productIDs[0])
let updates = store.observeTransactions { update in
    // `update` has the product id, transaction id, and revoked or expired state.
    let owned = await store.currentEntitlements()
    // The app saves `owned`. Revoked transactions are already omitted.
}
store.setUnverifiedHandler { event in
    // Record a non-fatal in the app. The kit does not import Crashlytics here.
    // `event` has the product id, transaction id when StoreKit decoded one, and the verification error.
}
try await store.sync()
try await store.presentOfferCodeRedemption()
```

`purchase` returns `.purchased`, `.pending` (Ask to Buy), or `.cancelled`. A thrown `StoreKitError.userCancelled` is also `.cancelled`. `Product.PurchaseError` has no cancellation case, so those errors still throw. It throws `StoreError.unavailable` when the store cannot be reached, `StoreError.unknownProduct` for an id the store does not know, and `StoreError.failedVerification` when the transaction signature does not check out. An unverified purchase or entitlement is omitted from `currentEntitlements()`, logged as `store unverified product <id> error <verification error>`, and passed to `setUnverifiedHandler`. The log line does not include the JWS, the receipt, or the transaction id.

Offer codes use Apple's sheet (`AppStore.presentOfferCodeRedeemSheet`, also available as `offerCodeRedemption(isPresented:backend:)`). The sheet does not return a product id. A redeemed code arrives on `Transaction.updates`, is finished, and then shows up in `currentEntitlements()`. `sync()` restores it later. There is no text field and no bypass code.

`FakeStoreBackend` is the stand-in for tests and previews. Set `redeemedProductID` before presenting the sheet to simulate a redeemed entitlement. `setPurchaseResult` applies to the next purchase of that product only, then the default success path returns. `deliverUnverified` exercises the unverified callback. `observeTransactions` can take a `StoreTransactionUpdate`. The closure with no arguments still compiles and is deprecated.

Logs use category `store` and name the outcome only, except an unverified transaction, which also includes the product id and the verification error. Receipts and JWS payloads are not written.

To make offer codes, in App Store Connect open the app, then Monetization, then Subscriptions or In-App Purchases, then the product, then Offer Codes. Create a custom code for that product and send the code to a friend. They redeem it in the app's sheet, or in the App Store. The kit does not create codes.

## KraigFirebase

Call this before any other Firebase use, then apply the Crashlytics collection policy. Pass the app's App Check factory in the closure. That closure still runs before `FirebaseApp.configure()`. The kit does not choose a provider.

```swift
let configured = FirebaseBootstrap.configureIfPossible(log: log) {
    AppCheck.setAppCheckProviderFactory(appCheckFactory)
}
if configured {
    crashlytics.applyCollectionPolicy(userOptOut: userOptOut, log: log)
}
```

Returns false when `GoogleService-Info.plist` is missing. A second call does not configure again and does not replace the factory. The plist stays in the app. Nothing from it is logged. Logs use category `firebase`.

Pass `useKraigAppCheck: true` to install `KraigAppCheck` before configure when the app does not pass its own factory. Debug builds and the simulator get the App Check debug provider. A release build on a device gets App Attest, or DeviceCheck when App Attest is not supported. The debug token is not logged. An `installAppCheckProvider` closure still wins over that option.

`I-COR000003` (`The default Firebase app has not yet been configured`) is logged by FirebaseCore's `+[FIRApp defaultApp]` when the default app pointer is nil. The kit has no static initializer that touches Firebase. `FirebaseBootstrap` only calls `FirebaseApp.configure()` after the plist check, and the feedback transport only builds a callable after `FirebaseApp.app()` is non-nil on the main actor. A background log about ten seconds after a successful configure is not that path: FirebaseCore 13.2.0 reads the default app pointer without the lock that writes it, and Firebase's own components (Sessions, Installations, Crashlytics, App Check) call `defaultApp` from background queues. The kit cannot clear that log after the default app exists.

## KraigShare

The app draws every image. The kit asks for them lazily and routes them.

```swift
let share = KraigShare(
    config: ShareLinkConfig(
        universalLinkHost: "links.example.com",
        appStoreID: "1234567890",
        providerToken: providerToken // nil until the provider token exists
    ),
    externalApps: ShareExternalApps(facebookAppID: facebookAppID), // nil hides Stories rows
    log: log
)
share.share(
    image: cardPNG,
    title: title,
    caption: caption,
    path: "/level/3",
    altText: altText,
    verticalImage: { portraitPNG },
    verticalClip: { clipURL },
    file: ShareFile(
        fileURL: routeFileURL,
        typeIdentifier: "com.topografix.gpx",
        fallbackTypeIdentifier: "public.xml",
        suggestedName: "route.gpx"
    )
)
```

`ShareLinkBuilder` builds `https://<host><path>?pt=<token>&ct=<campaign>` and the fallback `https://apps.apple.com/app/id<appId>?pt=<token>&ct=<campaign>&mt=8`. The default campaign is `share-<destination>` (`ct=share-messages`, `ct=share-tiktok`, and so on). Pass `campaign: .exact("settings_share")` on `share` or `SharePayload` to use one token for every destination, or `.perDestination(prefix:)` for `<prefix>-<destination>`. The same `ct` is written on the universal link, the App Store fallback, and the caption link. Tokens are limited to 40 letters, numbers, hyphens, and underscores. `pt` is omitted when the app has no provider token. A full URL passed as the path keeps its path and query, and the configured host replaces the original host.

| Destination | Format | How the link travels |
| --- | --- | --- |
| Messages | Rich `LPLinkMetadata` bubble with the card image, plus the file when one was passed | `ct=share-messages` on the universal link. The metadata is on the same item that returns that URL. `url` and `originalURL` are the smart link, and `imageProvider` and `iconProvider` are the card |
| Instagram Stories | 9:16 clip, or the 9:16 still | Link sticker (`contentURL`) and `ct=share-instagram-stories`. A file is omitted |
| Facebook Stories | 9:16 clip, or the 9:16 still | Link sticker and `ct=share-facebook-stories`. A file is omitted |
| TikTok | 9:16 clip, or the 9:16 still | Caption and link copied to the pasteboard, `ct=share-tiktok`. A file is omitted |
| Mail | Wide card, caption, link, and the file when one was passed | `caption — link`, `ct=share-mail` |
| X, Threads, WhatsApp, Slack | Wide card plus caption | `caption — link`, `ct` named for that destination. A file is omitted |
| Save to Photos, Copy | Full-resolution card | Link copied with the image. A file is omitted |
| Anything else | Wide card, caption, and the file when one was passed | `caption — link`, `ct=share-other` |

`ShareImageRendering.pngData(of:size:scale:)` renders a view the app supplies. `ShareImageFooter.addingFooter(to:text:)` draws one caller-supplied line along the bottom. Neither one is a card template.

Stories rows stay hidden until the app passes a Meta app id and that app is installed. The app's Info.plist `LSApplicationQueriesSchemes` needs `instagram-stories`, `facebook-stories`, `tiktok`, and `snssdk1233`. TikTok's row copies the caption and opens TikTok. Putting the clip into TikTok's composer needs TikTok's Share Kit, which is not in this package.

`ShareFile` is optional. Pass a file URL and a UTI such as `com.topografix.gpx`. If that type is not registered on the device, the kit uses the fallback (`public.xml` here, or `public.data` when the fallback is also unknown). Messages gets the bubble and the file. Mail gets the file attached with the caption and the link. Stories, TikTok, Photos, Copy, X, WhatsApp, Slack, and Threads get nil for the file item, so the rest of the share still goes out.

Logs use category `share` and record the destination, the format, and the activity type. Captions, paths, file names, file contents, and the provider token are not written.

Check the Messages bubble on a device. The simulator can still fetch a remote preview, so it will not prove that the custom card won. On a device, the bubble should show the card image and the universal-link host, not the App Store's own preview, and the file should sit next to that bubble. Mail should show the file as an attachment along with the caption and the link.

The universal link opens the app only after the domain hosts an `apple-app-site-association` file and a small page that redirects everyone else to the App Store URL, keeping `pt` and `ct`. This package does not host that.

## KraigRating

The app reports launches and positive events. It also sets `suppression` to `.midActivity` or `.afterNegativeMoment` around moments that must not ask. Defaults are three events, 120 days between prompts, once per version, and no prompt on the first launch.

```swift
let rating = RatingGate(store: UserDefaultsRatingStore(defaults: .standard), version: version, log: log)
rating.noteLaunch()
rating.recordSignificantEvent()
rating.requestReviewIfEligible(using: SystemReviewRequester())
```

SwiftUI can use `.kraigRatingPrompt(when:token, gate: rating)`, which calls `requestReview`.

Logs use category `rating` and name the skip reason only.

## KraigWhatsNew

```swift
let tracker = WhatsNewTracker(store: UserDefaultsWhatsNewStore(defaults: .standard), currentVersion: version)
if tracker.peek().shouldShow {
    // The app presents its own screen, then:
    tracker.markSeen()
}
```

`peek()` is `.firstInstall` when nothing is stored, `.upgrade` when the numeric version increased, `.downgrade` when it decreased, and `.sameVersion` otherwise. `1.2` and `1.2.0` are the same version. Only `.upgrade` has `shouldShow == true`. `markSeen()` on a fresh install records the version so the next launch is not an upgrade.

`WhatsNewView` is a system list of `WhatsNewItem` values the app supplies. Pass `title` to replace the heading. Pass `symbolName` or `icon` on an item, and `iconColor` to tint it. Pass `versionBadge` for a caption, and `header` for a view above the list. Presented as a sheet, the view shows the grab bar (`presentationDragIndicator(.visible)`) and dismisses by dragging. There is no Done, Cancel, or Close button. `onDismiss` runs when the view disappears, which is the drag dismiss. `dismissTitle` is still accepted so existing callers compile, and it is not shown. When `WhatsNewStyle.background` is set, list rows use it and the system scroll background is hidden. Set `rowBackground` for a row fill that is not the sheet color. `iconWidth` (default 28) keeps titles lined up when any item has an icon. `versionBadgeFont`, `versionBadgeForeground`, and `versionBadgeBackground` style the badge; a background draws a capsule.

```swift
.sheet(isPresented: $showWhatsNew) {
    WhatsNewView(title: title, items: items, onDismiss: { tracker.markSeen() })
        .whatsNewStyle(WhatsNewStyle(tint: tint, background: background))
}
```

`WhatsNewStyle.system` leaves every color nil, so the sheet uses the system colors. Set only the colors the app wants to replace. The kit does not include an app's colors.

## KraigFeedback

No sign-in. The report is the message (emails and key-like secrets stripped per line), the redacted `recentEntries`, and the app id, version, build, system version, hardware model, and channel. The model is the machine identifier, not the device name. TestFlight is a sandbox receipt, or a debug build. Otherwise the channel is production.

```swift
let sender = FeedbackSender(
    log: log,
    transport: CallableFeedbackTransport(),
    store: UserDefaultsFeedbackStore(),
    device: FeedbackContext.deviceInfo()
)
let view = FeedbackFormView(sender: sender, title: title, messagePrompt: prompt, sendTitle: send)
let result = await sender.submit()
let codeLine = sender.failureDetail?.codeLine
```

`CallableFeedbackTransport` calls `feedbackToGithub`. Every send uses `httpsCallable(name, options: HTTPSCallableOptions(requireLimitedUseAppCheckTokens: true))`, so the Functions SDK attaches a fresh limited-use App Check token. The function consumes that token. A cached token is refused from the second send on. If Firebase is not configured, `submit()` returns `.notConfigured` and leaves the draft in place.

Failures stay distinct:

| `FeedbackError` | When |
| --- | --- |
| `rateLimited` | The client limit, or the function's `resource-exhausted` |
| `invalid` | The function returned `invalid-argument` |
| `unavailable` | The network failed, or the function could not be reached |
| `appCheck` | A token fetch failure or `DCError` in the error chain, a Functions `unauthenticated` response, or `failed-precondition` whose message is App Check |
| `rejected` | Any other refusal, including `failed-precondition` that is not App Check |

This callable has no user sign-in, so `unauthenticated` is App Check refusing the request before the handler runs. `sender.failureDetail` and `sender.onFailure` carry the domains and codes (the NSError, its underlying errors, an HTTP status when one is present, and App Check or DeviceCheck codes). The description text, the message, and the token are not included. On a transport failure the form shows a small line, `Error code: …`, under the status.

FirebaseFunctions 13.1.1 through 13.2.0 does not throw when a limited-use token fetch fails. It attaches the placeholder token, the function refuses that call, and the refusal is `.appCheck`. A DeviceCheck code is included when that error is on the thrown error's chain.

`FeedbackFormView` puts Send in the top-right navigation-bar button (`.confirmationAction`). Send is disabled while a send is in progress and while a client rate limit is in effect. Presented as a sheet, it shows the grab bar and dismisses by dragging. There is no Done, Cancel, or Close button. Dismissing the sheet does not cancel an in-flight send (`beginSubmit()` keeps the task on the sender). Labels are parameters. `FeedbackFormStyle.system` leaves every color nil. Pass a style, or set the `feedbackFormStyle` environment value, for the app's tint and background. The success checkmark uses that tint.

While a send is in flight, a centered spinner overlay with `Sending…` covers the form on a translucent blur, and the bottom status line is hidden. After a successful send the form keeps `Thanks! Feedback sent.` on the same blur. When the 30-second cooldown applies, it adds a live `Please wait N seconds before sending more feedback.` countdown under that text; Send returns at zero. When the 8-per-day cap applies, it adds `You've reached today's feedback limit. You can send more tomorrow.` The sheet is not closed automatically in those cases, so the wait is visible if the form is reopened. When no client limit applies, the confirmation stays for 1.75 seconds, announces to VoiceOver, runs `onSent`, and closes the sheet. Pass another `FeedbackSentConfirmation` to change the title text or the duration. Pass `sentConfirmation: nil` to skip the overlay; `onSent` then runs as soon as the send succeeds. The app catalog can override those strings.

The kit owns the form's framing. Horizontal padding is 24 points, vertical padding is 16, and the stack spacing is 12. The message box fills the sheet down to the bottom safe area, or the top of the keyboard, and never shorter than 96 points. A visible status line, error-code line, or footnote takes space from that box. `FeedbackFormStyle.messageMinimumHeight` is deprecated and ignored. Style the colors, the Send font, the message background, the border, and the footnote. The message prompt wraps. The message box identifier is `kraigkit.feedback.message` and Send is `kraigkit.feedback.send`.

`CallableFeedbackTransport()` asks the Functions SDK for one limited-use token (`requireLimitedUseAppCheckTokens`) and sends that token. `appCheckTokens` and `limitedUseToken` are deprecated and are not called, because `httpsCallable` cannot attach a token you already fetched. Pass `simulateAppCheckFailure: true` to throw `.appCheck` before the Firebase-configured check, including when Firebase is not configured. That error's code line includes `http 403`. An App Check error from a real SDK call is still `.appCheck`.

`UserDefaultsFeedbackStore` keeps the draft and a random rate-limit id. Reading the id counts as use. After one hour with no read the next read replaces it, so the id is not a lifetime identifier. Pass `idleInterval` to change that hour. A key left by an older build, with no last-used time, is replaced on the next read. The client limit (30 seconds, 8 per day) is separate and still uses the submission dates.

`KraigFeedback`, `KraigRating`, and `KraigWhatsNew` ship `PrivacyInfo.xcprivacy`. Each declares `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1` and `NSPrivacyTracking` false. `KraigStoreKit` does not read `UserDefaults`, so it has no privacy manifest.

```swift
.sheet(isPresented: $showFeedback) {
    FeedbackFormView(sender: sender, title: title, messagePrompt: prompt, sendTitle: send)
        .feedbackFormStyle(FeedbackFormStyle(tint: tint, background: background))
}
```

A client limit (30 seconds, 8 per day) runs before the request. The function rate-limits again, using the rotating id above. Logs use category `feedback` and do not include the message or the token. A transport failure log includes the error's domain and code line.

The form can attach one screenshot with the system photo picker. The button title defaults to `Attach screenshot` and the remove title to `Remove`. `FeedbackFormStyle.screenshotButtonTint` colors that control, its photo icon, the thumbnail stroke, and Remove. Nil uses the form tint. Send stays on `tint`. `.feedbackFormStyle(FeedbackFormStyle(tint: tint, screenshotButtonTint: screenshotTint))` `sender.attachScreenshot(_:)` sets the same single image from the app. The kit re-encodes it to JPEG before the callable: long edge at most 1920 pixels, quality about 0.7, and about 1.5 MB at most. That new file does not copy EXIF or GPS. The payload adds `screenshot` as base64 only when an image is present. There is no Firebase Storage dependency in the kit. `PhotosPicker` does not need `NSPhotoLibraryUsageDescription`, because the app receives only the picture the person picked. The privacy manifest lists photos or videos for app functionality, not linked and not used for tracking.

The function, its tests, and the deploy steps are in `functions/feedback-to-github/README.md`. Deploying it and creating `GITHUB_FEEDBACK_TOKEN` are not part of this package. Adding `FeedbackError.appCheck` and `FeedbackError.invalid` means a switch on `FeedbackError` has to handle those cases.

## KraigMoreApps

The kit lists Lost in Spacey (`1061237934`, `com.ktw.spacey`), RideSpeed (`1507079238`, `com.v2kapps.motometer`), and Boing (`6450435508`, `com.ktw.boing`). The app whose bundle id is `Bundle.main.bundleIdentifier` is hidden. Pass `overrides` to replace an entry (tagline, icon, universal link) and `additional` to add one. Pass `apps` to `MoreAppsView` to use your own list. The source app is still hidden.

Each row shows an icon, a name, and a short description. A value the host app sets on the entry wins. Otherwise the row uses the live App Store listing, then the bundled catalog. Bundled taglines are Lost in Spacey “Get home before the void takes you.”, RideSpeed “Speedometer, map and altimeter built for motorcyclists.”, and Boing “Bounce, break bricks and beat your best round.” Boing’s id `6450435508` is not on the public lookup yet, so that bundled name, tagline, and monogram are what the row shows until it is listed.

The lookup is `https://itunes.apple.com/lookup?id=<appStoreID>&country=<country>&lang=<lang>`. Country defaults to `Locale.current.region` in lowercase, or `us`. Language defaults to the device language and region in iTunes form, such as `en_us`. Pass `MoreAppsLookupLocale(country:language:)` to override either one. The cache key includes the country and language, so a locale change fetches again. It reads `trackName`, `description`, `artworkUrl512` (then `artworkUrl100`), and, when present, the rating and genre. The short description is the first sentence of `description`, cut to about 90 characters on a word boundary. The record and the icon refresh at most once a day. A lookup with `resultCount` 0 is cached as no live data, so it is not requested again until the next day, and it does not surface an error. The monogram stays in the icon tile until artwork arrives. Text uses a redacted shimmer only while the first load is in flight and nothing is cached. The lookup is HTTPS, so the app does not need an Info.plist change.

Pass an `Image`, or an asset or symbol name, to keep that icon. `MoreAppsStyle` sets colors and the title, subtitle, and caption fonts. The kit owns the row: a 60 point icon with a continuous corner, a hairline, and a soft shadow; the name; up to two lines of tagline; a genre and star caption when the store has them; and a capsule that says Open when `canOpenURL` succeeds for the universal link, otherwise View. Set `openTitle` and `viewTitle` to replace those words, or call `buttonTitles(open:view:)` with `LocalizedStringResource` values from the host app. The other kit strings (`More Apps`, `Other apps from Kraig`, `No other apps`, and the App Store hint) are read from the app catalog when it defines that key, and otherwise from the module catalog. A known `primaryGenreId` is localized the same way. An unknown id keeps `primaryGenreName`. Stars appear only when the listing includes both a rating and a count of at least 1. VoiceOver reads the name, the tagline, and an App Store hint as one element. Framing stays 24 points horizontal, 16 vertical, and 12 between rows.

A tap opens the universal link with `universalLinksOnly` when the other app is installed. Otherwise the default, `MoreAppsPresentation.appStoreApp`, opens `https://apps.apple.com/app/id<ID>` in the App Store app, including the `ct` campaign token, so the page has no in-app close button. Pass `presentation: .storeSheet` to present `SKStoreProductViewController` instead. There is no More Apps banner.

The kit owns the list framing: 24 point horizontal padding, 16 point vertical padding, and 12 point spacing between rows. `MoreAppsLinkRow` is the Settings label. It does not add padding or a chevron, so a `NavigationLink` can wrap it.

```swift
NavigationLink {
    MoreAppsView(providerToken: providerToken, presentation: .appStoreApp)
} label: {
    MoreAppsLinkRow()
}
.moreAppsStyle(MoreAppsStyle(tint: tint, rowBackground: row, openTitle: openTitle, viewTitle: viewTitle))
```

## Tests

GitHub Actions runs `scripts/ios-simulator-tests.sh` on a `macos-15` runner and selects the newest Xcode 26 installed on that image. macOS 26 runners were being cancelled before a machine was assigned. The script builds for an available iPhone simulator and runs the test schemes, including a Swift 5 language-mode target that imports every product's public API.

A second job runs the feedback function tests on `ubuntu-latest` with Node 22.

On a Mac:

```bash
bash scripts/ios-simulator-tests.sh
```

The function tests, from `functions/feedback-to-github`:

```bash
npm ci
npm test
npm run typecheck
```
