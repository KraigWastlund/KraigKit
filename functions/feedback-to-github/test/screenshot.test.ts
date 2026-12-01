import assert from "node:assert/strict";
import test from "node:test";
import { FeedbackFailure, buildIssue, handleFeedback, validate, type GitHubIssues } from "../src/feedback.js";
import {
  deleteExpiredScreenshots,
  feedbackScreenshotMarkdown,
  jpegFromBase64,
  publicScreenshotURL,
  screenshotIsExpired,
  screenshotObjectName,
  SCREENSHOT_MAX_AGE_MS,
} from "../src/screenshot.js";

const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xd9]);
const jpegBase64 = jpeg.toString("base64");

function payload(overrides: Record<string, unknown> = {}) {
  return {
    message: "Button did nothing",
    logs: [
      {
        timestamp: "2026-11-17T00:00:00Z",
        level: "info",
        category: "session",
        message: "launch",
        source: "App/Session.swift:12",
      },
    ],
    appID: "test.app",
    version: "1.2",
    build: "9",
    systemVersion: "17.0",
    deviceModel: "iPhone17,2",
    channel: "testflight",
    rateLimitKey: "rate-key-abc12345",
    ...overrides,
  };
}

test("jpeg magic and size are required", () => {
  assert.equal(jpegFromBase64(undefined), null);
  assert.equal(jpegFromBase64(""), null);
  const decoded = jpegFromBase64(jpegBase64);
  assert.ok(Buffer.isBuffer(decoded));
  assert.equal((decoded as Buffer).equals(jpeg), true);
  assert.throws(() => validate(payload({ screenshot: Buffer.from([0x89, 0x50, 0x4e, 0x47]).toString("base64") })), (error: unknown) => {
    return error instanceof FeedbackFailure && error.code === "invalid";
  });
  assert.throws(() => validate(payload({ screenshot: 12 })), (error: unknown) => {
    return error instanceof FeedbackFailure && error.code === "invalid";
  });
});

test("issue embeds a stable https image and omits the bytes", () => {
  const url = publicScreenshotURL("my-app.appspot.com", screenshotObjectName("ab".repeat(32)) as string);
  assert.equal(url.includes("?"), false);
  assert.equal(url.includes("token"), false);
  assert.equal(url.startsWith("https://storage.googleapis.com/my-app.appspot.com/feedback-screenshots/"), true);
  const issue = buildIssue(validate(payload({ screenshot: jpegBase64 })), url);
  assert.match(issue.body, /!\[Screenshot\]\(https:\/\/storage\.googleapis\.com\//);
  assert.equal(issue.body.includes(jpegBase64), false);
  assert.equal(feedbackScreenshotMarkdown("https://storage.googleapis.com/bucket/a.jpg?token=sekret"), null);
  const plain = buildIssue(validate(payload()));
  assert.equal(plain.body.includes("![Screenshot]"), false);
});

test("screenshots older than 90 days are deleted", async () => {
  const now = Date.parse("2026-11-20T00:00:00Z");
  const old = new Date(now - SCREENSHOT_MAX_AGE_MS - 1000).toISOString();
  const fresh = new Date(now - SCREENSHOT_MAX_AGE_MS + 1000).toISOString();
  assert.equal(screenshotIsExpired(old, now), true);
  assert.equal(screenshotIsExpired(fresh, now), false);
  assert.equal(screenshotIsExpired(undefined, now), false);
  const deleted: string[] = [];
  const count = await deleteExpiredScreenshots(
    [
      { name: "feedback-screenshots/old.jpg", timeCreated: old, delete: async () => { deleted.push("old"); } },
      { name: "feedback-screenshots/fresh.jpg", timeCreated: fresh, delete: async () => { deleted.push("fresh"); } },
      { name: "other/file.jpg", timeCreated: old, delete: async () => { deleted.push("other"); } },
    ],
    now,
  );
  assert.equal(count, 1);
  assert.deepEqual(deleted, ["old"]);
});

test("upload failure still files the issue without the image", async () => {
  const requests: { body: string }[] = [];
  const github: GitHubIssues = {
    async createIssue(request) {
      requests.push(request);
      return { number: 3, url: "https://github.com/example/app/issues/3" };
    },
  };
  const result = await handleFeedback({
    appCheckAppId: "app",
    payload: payload({ screenshot: jpegBase64 }),
    repo: "example/app",
    token: "test-token-value-not-a-real-secret",
    now: Date.now(),
    limiter: { async take() { return { allowed: true, retryAfterMs: 0 }; } },
    github,
    screenshots: {
      async savePublicJpeg() {
        throw new Error("acl-denied");
      },
    },
    randomHex: "ab".repeat(32),
  });
  assert.equal(result.number, 3);
  assert.equal(requests[0].body.includes("![Screenshot]"), false);
  assert.equal(requests[0].body.includes(jpegBase64), false);
});
