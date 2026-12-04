# Changelog

Versions follow the tags. 0.3.5 is the unreleased work on top of 0.3.4.

## 0.3.5

- `FeedbackFormStyle.screenshotButtonTint` colors Attach screenshot, its photo icon, the thumbnail stroke, and Remove. Nil keeps the current tint. Send is unchanged. `.feedbackFormStyle(FeedbackFormStyle(tint: tint, screenshotButtonTint: screenshotTint))`

## 0.3.4

- After feedback is sent, the confirmation keeps “Thanks! Feedback sent.” and, when the client rate limit applies, adds an explanation under it: a live “Please wait N seconds before sending more feedback.” countdown (Send returns at zero), or “You've reached today's feedback limit. You can send more tomorrow.” The sending and sent overlays use a translucent blur. Dismissing the sheet does not cancel an in-flight send. The app catalog can override those strings.

## 0.3.3


- While feedback is sending, the form shows a centered spinner overlay with `Sending…` (the app catalog can override that string). The bottom status line is hidden for that state, so the two never appear together.
- The feedback Cloud Function writes a marketing name next to the hardware model in the GitHub issue, for example `iPhone 16 Pro (iPhone17,1)`. Unknown identifiers stay as the raw id.

## 0.3.2

- Feedback can include one screenshot. The form has an Attach screenshot control, and the app can set one image on the sender. It is re-encoded as JPEG, at most 1920 points on the long edge and about 1.5 MB, with EXIF and GPS removed, then sent as base64. The function stores it with the Admin SDK and embeds a stable https URL in the issue. Storage rules deny client access. Screenshots older than 90 days are deleted.

## 0.3.1

- More Apps strings are taken from the app catalog when it defines the same key, and otherwise from the kit catalog.
- Known App Store genres are localized from `primaryGenreId`. An unknown id uses `primaryGenreName`. German is included for those genres and the row chrome.
- Stars show only when the lookup includes both `averageUserRating` and a `userRatingCount` of at least 1.

## 0.3.0

- Breaking: `moreAppsOverlay` and the App Store banner (`SKOverlay`) are removed. More Apps is only the Settings row.
- The iTunes lookup sends `country` and `lang`, defaulting to the device locale (`us` and `en_us` when those are missing). The cache key includes both, and the host can override them with `MoreAppsLookupLocale`.
- A row opens the App Store app by default (`MoreAppsPresentation.appStoreApp`). `storeSheet` still presents the in-app store. Installed apps still open through their universal link.
- More Apps chrome (`Open`, `View`, `More Apps`, and the other row strings) is in the module string catalog. `MoreAppsStyle.openTitle` and `viewTitle` override the button.
- Boing’s bundled tagline is “Bounce, break bricks and beat your best round.”

## 0.2.10

- More Apps rows show the App Store icon, name, and a short description, cached for a day. A host override wins, then the live listing, then the bundled name and tagline. A lookup with no results is cached as no live data and does not raise an error. `MoreAppsIconLoader` is a deprecated name for `MoreAppsMetadataLoader`.

## 0.2.9

- `KraigMoreApps` lists Lost in Spacey, RideSpeed, and Boing, hides the current bundle id, and lets an app override or add entries. A tap tries the entry's universal link, then presents the in-app store with `ct` like `boing-moreapps` and `pt` when a provider token is set. `.moreAppsOverlay(isPresented:)` shows one other app. The kit owns the list padding and spacing. `MoreAppsStyle` is colors and fonts.
- A More Apps row with no `icon` or `iconAssetName` loads the App Store artwork (`artworkUrl512`, then `artworkUrl100`) over HTTPS. The icon is cached in memory and on disk and refreshes at most once a day. The monogram tile stays until the image arrives, or if the fetch fails.
- `simulateAppCheckFailure` throws before the Firebase-configured check, so a missing Firebase app still returns `.appCheck`. The error includes HTTP 403 (`http 403` on the code line).
- `FeedbackFormStyle.messageMinimumHeight` is deprecated and ignored.
- `UserDefaultsFeedbackStore` replaces its rate-limit id after one hour with no read. `idleInterval` changes that hour. An id with no last-used time is replaced on the next read.
- `KraigFeedback`, `KraigRating`, and `KraigWhatsNew` include `PrivacyInfo.xcprivacy` with `NSPrivacyAccessedAPICategoryUserDefaults` reason `CA92.1` and `NSPrivacyTracking` false. `KraigStoreKit` does not read `UserDefaults`.

## 0.2.8

- The feedback message box fills the sheet down to the safe area or the keyboard, and never shorter than 96 points. A visible status line shrinks the box. Framing is fixed: 24 point horizontal padding, 16 point vertical padding, 12 point spacing. `messageMinimumHeight` is still accepted and is ignored.
- `appCheckTokens` and `limitedUseToken` are deprecated and are not called. `simulateAppCheckFailure` throws `.appCheck` before the callable so tests can exercise that failure.

## 0.2.7

- An injected `appCheckTokens` or `limitedUseToken` is not fetched. `httpsCallable` cannot attach that token, so every send still uses one SDK limited-use token. App Check errors from that call are still `.appCheck`.
- `importTestFlightFeedback` runs every 30 minutes, reads TestFlight screenshot and crash feedback from App Store Connect, and opens a GitHub issue labeled `feedback` and `testflight`. Crash submissions also try the `crash` label. Firestore collection `testflightFeedback` stops duplicates. The first run files only the last 7 days.

## 0.2.6

- A feedback send fetches one App Check token. The default path lets the Functions SDK fetch the limited-use token. An injected `appCheckTokens` or `limitedUseToken` is that one fetch, and the SDK is not asked for a second limited-use token. A thrown fetch is still `.appCheck`.
- `WhatsNewStyle.rowBackground` fills rows separately from the sheet background. Nil keeps the previous row color.
- Item icons use `iconWidth` (default 28) when any item has an icon, so titles line up.
- The version badge can set `versionBadgeFont`, `versionBadgeForeground`, and `versionBadgeBackground`. A background draws a capsule.
- `FeedbackFormStyle` adds `messageMinimumHeight` (default 120), `messageBorderColor` (nil is the separator), and `messageBorderWidth` (default 1).

## 0.2.5

- Feedback strings (`Thanks! Feedback sent.` and `Error code: %@`) ship in the module string catalog. The app bundle is checked first, so an app catalog can override them.
- `FeedbackFormStyle` can set the Send font, the message box background, and a footnote. The form also takes a footnote view. The message prompt wraps to more than one line.
- The message box and Send button have accessibility identifiers `kraigkit.feedback.message` and `kraigkit.feedback.send`.
- `WhatsNewItem` can carry an SF Symbol name or an image, plus an icon color. `WhatsNewView` takes a header view and a version badge. A style background is applied to list rows and hides the system scroll background.
- `CallableFeedbackTransport` accepts a `FeedbackAppCheckTokenProviding` or a `limitedUseToken` closure. The default fetches the real limited-use token and does not log it.
- `KraigAppCheck` is a debug-or-App-Attest factory. `FirebaseBootstrap.configureIfPossible` takes `useKraigAppCheck`, which installs it when the app does not pass its own factory.

## 0.2.4

- `CallableFeedbackTransport` sends with `requireLimitedUseAppCheckTokens`.
- `FeedbackError` distinguishes `appCheck` and `invalid` from `rateLimited`, `unavailable`, and `rejected`.
- A failed send exposes domains and codes on `failureDetail` and shows `Error code: …`. Tokens and the message are not included.
- After a successful send the form shows a checkmark and thanks, tells VoiceOver, then closes the sheet.
- Feedback and What's New sheets show the grab bar and have no Done, Cancel, or Close button. Send is the top-right confirmation button. Colors come from `FeedbackFormStyle` and `WhatsNewStyle`.

## 0.2.3

- Share links can use one campaign token for every destination, or a per-destination prefix.

## 0.2.2

- Share can attach a file. Messages keeps the link card and the file. Other destinations omit the file.

## 0.2.1

- StoreKit reports unverified transactions without logging the receipt or JWS.
- The feedback Cloud Function can be built and deployed. CI does not deploy it.

## 0.2.0

- Adds `KraigStoreKit`, `KraigFirebase`, `KraigShare`, `KraigRating`, `KraigWhatsNew`, and `KraigFeedback`, plus the `feedbackToGithub` function.

## 0.1.0

- Adds `KraigLogging` and `KraigCrashlytics`.
