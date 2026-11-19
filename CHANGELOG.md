# Changelog

Versions follow the tags. 0.2.5 is the unreleased work on top of 0.2.4.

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
