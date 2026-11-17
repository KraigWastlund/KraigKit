# feedback-to-github

Callable Cloud Function that turns a KraigFeedback submission into a GitHub issue. This folder is source and tests only. Do not deploy it from this repository, and do not create a GitHub token here.

The function name is `feedbackToGithub`. KraigFeedback calls that name.

## What it does

- Requires App Check (`enforceAppCheck` and `consumeAppCheckToken`). There is no user sign-in.
- Validates the message, device fields, channel, and log lines.
- Rate-limits each caller (5 requests per hour) using a hash of the client's rate-limit key in Firestore collection `feedbackRateLimits`. The raw key and the GitHub token are not stored.
- Opens an issue in the repo named by `GITHUB_FEEDBACK_REPO`.
- Labels are `feedback` and either `testflight` or `production`. The `claude` label is never applied.
- The title is the first line of the message. The body has the message, app id, version, build, system version, device model, channel, and the logs inside a collapsed `<details>` block.
- Emails and token-shaped strings in the message and logs are replaced before the issue is created.

## Secret

The GitHub token is read only from Firebase Secret Manager, secret name `GITHUB_FEEDBACK_TOKEN`.

Create a fine-grained personal access token with Issues write on the app repositories and nothing else. Store it with:

```bash
firebase functions:secrets:set GITHUB_FEEDBACK_TOKEN
```

Do not put the token in the app, this repo, a `.env` file, logs, or an issue.

## Deploy (Kraig)

These steps are for the app's Firebase project. Lost in Spacey's project is `lost-in-spacey-ktw`. This package does not run them.

1. Install the Firebase CLI and select the app's project.
2. Create the `feedback`, `testflight`, and `production` labels in the destination GitHub repo. Do not add `claude`.
3. Set the secret as above.
4. Set `GITHUB_FEEDBACK_REPO` to the destination repo, for example `KraigWastlund/lost-in-spacey-2026`. Deploy prompts for the parameter when it is unset. A local uncommitted `.env` file in this directory can also hold it:

```text
GITHUB_FEEDBACK_REPO=owner/repo
```

5. From this directory, after `npm ci`:

```bash
firebase deploy --only functions:feedbackToGithub
```

6. Turn on App Check enforcement for Cloud Functions in the Firebase console.

Until that deploy exists, KraigFeedback returns a not-configured or unavailable error and keeps the typed message.

## Tests

```bash
npm ci
npm test
npm run typecheck
```

Tests mock the GitHub API. They do not call GitHub and they do not use a real token.
