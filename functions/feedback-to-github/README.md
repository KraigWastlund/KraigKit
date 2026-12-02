# feedback-to-github

Callable Cloud Function that turns a KraigFeedback submission into a GitHub issue. The function builds to `lib/` and can be deployed with the Firebase CLI. This repository's CI builds and tests it. CI does not deploy it, and it does not create a GitHub token.

The function name is `feedbackToGithub`. KraigFeedback calls that name. It runs on Node 22.

## What it does

- Requires App Check (`enforceAppCheck` and `consumeAppCheckToken`). There is no user sign-in. KraigFeedback sends a limited-use App Check token on every call, because a consumed token cannot be reused.
- Validates the message, device fields, channel, and log lines.
- Rate-limits each caller (5 requests per hour) using a hash of the client's rate-limit key in Firestore collection `feedbackRateLimits`. The raw key and the GitHub token are not stored.
- Opens an issue in the repo named by `GITHUB_FEEDBACK_REPO`.
- Labels are `feedback` and either `testflight` or `production`. The `claude` label is never applied.
- The title is the first line of the message. The body has the message, app id, version, build, system version, device model (a marketing name plus the hardware id when known, for example `iPhone 16 Pro (iPhone17,1)`), channel, and the logs inside a collapsed `<details>` block.
- Emails and token-shaped strings in the message and logs are replaced before the issue is created.
- An optional `screenshot` field is base64 JPEG. It must start with JPEG magic bytes and stay under about 1.5 MB. The bytes, tokens, and signed URLs are not logged.

## Screenshots

The Admin SDK writes the JPEG to the project's default Storage bucket at `feedback-screenshots/<64 hex chars>.jpg`. The object is saved with a public-read ACL. The issue embeds `https://storage.googleapis.com/<bucket>/feedback-screenshots/<id>.jpg`. That URL has no query string, token, or signature, so it is not dropped the way a signed TestFlight image URL is.

`storage.rules` denies every client read and write. The Firebase client SDKs cannot list or fetch the objects. The Admin SDK bypasses those rules, and the public GCS URL is what GitHub fetches. This needs object ACLs, so the default bucket cannot use uniform bucket-level access. If `public: true` fails, the issue is still opened and the screenshot is left out.

`deleteOldFeedbackScreenshots` runs every 24 hours and deletes objects under that prefix whose create time is older than 90 days. It logs only the count.

Deploying the function or the storage rules is not part of this package. From the repo root, when you are ready:

```bash
firebase deploy --only functions:feedbackToGithub,functions:deleteOldFeedbackScreenshots,storage
```

## Secret and parameter

The GitHub token is read only from Firebase Secret Manager, secret name `GITHUB_FEEDBACK_TOKEN`, through `defineSecret`.

`GITHUB_FEEDBACK_REPO` is a `defineString` parameter. It is not a secret. Set it per Firebase project. Do not commit a `.env` file.

Create a fine-grained personal access token with Issues write on the app repositories and nothing else. Store it with the command below. Do not put the token in the app, this repo, a `.env` file, logs, or an issue.

## Build

From `functions/feedback-to-github`:

```bash
npm ci
npm run build
```

`npm run build` writes `lib/index.js`. `package.json` `main` is `lib/index.js`.

## Deploy (Kraig)

Run these from the repository root, where `firebase.json` lives. They are not run by CI. Replace `PROJECT_ID` and `OWNER/REPO` with the app's Firebase project and GitHub repo. Lost in Spacey's project is `lost-in-spacey-ktw`. This repo does not select a Firebase project.

```bash
firebase use PROJECT_ID
printf '%s\n' 'GITHUB_FEEDBACK_REPO=OWNER/REPO' > functions/feedback-to-github/.env.PROJECT_ID
firebase functions:secrets:set GITHUB_FEEDBACK_TOKEN
firebase deploy --only functions:feedbackToGithub
```

`firebase.json` sets the functions source to `functions/feedback-to-github` and runs `npm run build` before deploy. The callable name stays `feedbackToGithub`.

Each project needs a Firestore database in Native mode with database id `(default)`. The rate limiter reads and writes the `feedbackRateLimits` collection there. `getFirestore()` uses that default database.

The function's compute default service account (`PROJECT_NUMBER-compute@developer.gserviceaccount.com` on a 2nd gen function) needs `roles/firebaseappcheck.tokenVerifier`. Without that role, `enforceAppCheck` cannot verify tokens. This package does not grant the role.

Create the `feedback`, `testflight`, and `production` labels in the destination GitHub repo before the first submission. Do not add `claude`. For TestFlight crash feedback, also create `crash`. If that label is missing, the issue is still opened and the body says the label was not applied.

## TestFlight feedback

`importTestFlightFeedback` runs every 30 minutes. It lists App Store Connect `betaFeedbackScreenshotSubmissions` and `betaFeedbackCrashSubmissions` for one app and opens a GitHub issue labeled `feedback` and `testflight`. Crash submissions also try the `crash` label. The issue has the tester comment (emails stripped), build, device model, OS version, and timestamp. Screenshot URLs are Markdown images only when they are https and have no token or signature query. A signed image URL is not copied into the issue.

Firestore collection `testflightFeedback` stores the submission id and the issue number so a submission is filed once. The first run files only the last 7 days and records older submissions as already seen.

### App Store Connect API key

The smallest role that can read both screenshot and crash feedback is **Developer**. Apple's crash-submission API allows Admin, App Manager, and Developer. Account Holder is not an API-key role. Marketing can view feedback in the website, and that role is not listed for the crash API.

In App Store Connect open Users and Access, then Integrations, then App Store Connect API. Create a key with the Developer role. Download the `.p8` once. The Issuer ID is on that page. The Key ID is on the key.

### Secrets and parameters

Secrets, set with the Firebase CLI from the repo root. Do not commit the `.p8` or paste it into a log or an issue.

```bash
firebase functions:secrets:set ASC_ISSUER_ID
firebase functions:secrets:set ASC_KEY_ID
firebase functions:secrets:set ASC_PRIVATE_KEY
```

`ASC_PRIVATE_KEY` is the whole `.p8` file, including the BEGIN and END lines. Pipe the file in so it is not echoed:

```bash
firebase functions:secrets:set ASC_PRIVATE_KEY < /path/to/AuthKey.p8
```

`ASC_APP_ID` is a `defineString` parameter, not a secret. It is the app's numeric App Store Connect id (App Store Connect, the app, App Information, Apple ID). Add it next to the GitHub repo in the project env file:

```bash
printf '%s\n' 'GITHUB_FEEDBACK_REPO=OWNER/REPO' 'ASC_APP_ID=1234567890' > functions/feedback-to-github/.env.PROJECT_ID
firebase deploy --only functions:importTestFlightFeedback
```

The scheduled function reuses `GITHUB_FEEDBACK_TOKEN` and `GITHUB_FEEDBACK_REPO`. Errors are logged as a name, code, and redacted message. The private key, the JWT, and the GitHub token are not logged.

An unexpected error is logged with `logger.error` as the error name, code, and a redacted message, then returned to the client as `internal`. The GitHub token and the request body are not logged.

After deploy, turn on App Check enforcement for Cloud Functions in the Firebase console if the function's `enforceAppCheck` option is not enough for that project.

Until that deploy exists, KraigFeedback returns a not-configured or unavailable error and keeps the typed message.

## Tests

```bash
npm ci
npm run build
npm test
npm run typecheck
```

Tests mock the GitHub API. They do not call GitHub and they do not use a real token.
