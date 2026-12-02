import assert from "node:assert/strict";
import test from "node:test";
import {
  FeedbackFailure,
  buildIssue,
  handleFeedback,
  internalErrorFields,
  labelsFor,
  MemoryRateLimiter,
  validate,
  type GitHubIssueRequest,
  type GitHubIssues,
} from "../src/feedback.js";

const token = "test-token-value-not-a-real-secret";
const repo = "example/app";

function payload(overrides: Record<string, unknown> = {}) {
  return {
    message: "Button did nothing\nSecond line",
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

function recordingGitHub(fail = false): { client: GitHubIssues; requests: GitHubIssueRequest[] } {
  const requests: GitHubIssueRequest[] = [];
  return {
    requests,
    client: {
      async createIssue(request) {
        requests.push(request);
        if (fail) throw new FeedbackFailure("github");
        return { number: 7, url: "https://github.com/example/app/issues/7" };
      },
    },
  };
}

test("labels are feedback plus the channel and never claude", () => {
  assert.deepEqual(labelsFor("testflight"), ["feedback", "testflight"]);
  assert.deepEqual(labelsFor("production"), ["feedback", "production"]);
  assert.equal(labelsFor("testflight").includes("claude"), false);
  assert.equal(labelsFor("production").includes("claude"), false);
});

test("channel claude is rejected", () => {
  assert.throws(() => validate(payload({ channel: "claude" })), (error: unknown) => {
    return error instanceof FeedbackFailure && error.code === "invalid";
  });
});

test("issue title is the first line and the body keeps logs in details", () => {
  const issue = buildIssue(validate(payload({ message: "First line\nAda <ada@example.com>" })));
  assert.equal(issue.title, "First line");
  assert.match(issue.body, /<details>/);
  assert.match(issue.body, /Recent logs/);
  assert.match(issue.body, /App: test\.app/);
  assert.match(issue.body, /Channel: testflight/);
  assert.match(issue.body, /&lt;redacted-email&gt;/);
  assert.equal(issue.body.includes("ada@example.com"), false);
  assert.equal(issue.body.includes("rateLimitKey"), false);
  assert.equal(issue.body.includes("rate-key-abc12345"), false);
  assert.deepEqual(issue.labels, ["feedback", "testflight"]);
});

test("rate limiter blocks the sixth call in the window", async () => {
  const limiter = new MemoryRateLimiter(5, 60_000);
  for (let index = 0; index < 5; index += 1) {
    const decision = await limiter.take("hashed", 1_000);
    assert.equal(decision.allowed, true);
  }
  const blocked = await limiter.take("hashed", 1_000);
  assert.equal(blocked.allowed, false);
  assert.ok(blocked.retryAfterMs > 0);
  const later = await limiter.take("hashed", 61_000);
  assert.equal(later.allowed, true);
});

test("handleFeedback requires App Check and does not put the token in errors", async () => {
  const github = recordingGitHub();
  await assert.rejects(
    handleFeedback({
      appCheckAppId: null,
      payload: payload(),
      repo,
      token,
      now: 1_000,
      limiter: new MemoryRateLimiter(),
      github: github.client,
    }),
    (error: unknown) => error instanceof FeedbackFailure && error.code === "app-check" && !String(error).includes(token),
  );
  assert.equal(github.requests.length, 0);
});

test("handleFeedback creates the issue with the mocked GitHub client", async () => {
  const github = recordingGitHub();
  const result = await handleFeedback({
    appCheckAppId: "1:app:ios:abc",
    payload: payload(),
    repo,
    token,
    now: 1_000,
    limiter: new MemoryRateLimiter(),
    github: github.client,
  });
  assert.equal(result.number, 7);
  assert.equal(github.requests.length, 1);
  assert.equal(github.requests[0].token, token);
  assert.deepEqual(github.requests[0].labels, ["feedback", "testflight"]);
  assert.equal(github.requests[0].title, "Button did nothing");
  assert.equal(github.requests[0].body.includes("rate-key-abc12345"), false);
  assert.equal(JSON.stringify(github.requests[0].body).includes(token), false);
});

test("a GitHub failure does not echo the token", async () => {
  const github = recordingGitHub(true);
  await assert.rejects(
    handleFeedback({
      appCheckAppId: "1:app:ios:abc",
      payload: payload({ channel: "production" }),
      repo,
      token,
      now: 2_000,
      limiter: new MemoryRateLimiter(),
      github: github.client,
    }),
    (error: unknown) => {
      const text = error instanceof Error ? `${error.name} ${error.message}` : String(error);
      return error instanceof FeedbackFailure && error.code === "github" && !text.includes(token);
    },
  );
});

test("internal error log keeps the code and drops tokens and the payload", () => {
  const secret = "github_pat_" + "a".repeat(22);
  const jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.signaturevalue";
  const error = Object.assign(new Error(`boom ${secret} bearer ${secret} token=${secret} ${jwt} ada@example.com`), {
    code: 13,
  });
  const fields = internalErrorFields(error);
  const encoded = JSON.stringify(fields);
  assert.equal(fields.name, "Error");
  assert.equal(fields.code, "13");
  assert.equal(encoded.includes(secret), false);
  assert.equal(encoded.includes(jwt), false);
  assert.equal(encoded.includes("ada@example.com"), false);
  assert.equal(encoded.includes("payload"), false);
  assert.match(fields.message, /<redacted-secret>/);
  assert.match(fields.message, /<redacted-email>/);
});

test("missing token or repo is misconfigured", async () => {
  const github = recordingGitHub();
  await assert.rejects(
    handleFeedback({
      appCheckAppId: "1:app:ios:abc",
      payload: payload(),
      repo: "",
      token,
      now: 1,
      limiter: new MemoryRateLimiter(),
      github: github.client,
    }),
    (error: unknown) => error instanceof FeedbackFailure && error.code === "misconfigured",
  );
  await assert.rejects(
    handleFeedback({
      appCheckAppId: "1:app:ios:abc",
      payload: payload(),
      repo,
      token: " ",
      now: 1,
      limiter: new MemoryRateLimiter(),
      github: github.client,
    }),
    (error: unknown) => error instanceof FeedbackFailure && error.code === "misconfigured",
  );
});

test("known device models show a marketing name and unknown ids stay raw", () => {
  const pro = buildIssue(validate(payload({ deviceModel: "iPhone17,1" })));
  assert.match(pro.body, /^- Model: iPhone 16 Pro \(iPhone17,1\)$/m);
  const unknown = buildIssue(validate(payload({ deviceModel: "iPhone99,1" })));
  assert.match(unknown.body, /^- Model: iPhone99,1$/m);
  assert.equal(unknown.body.includes("iPhone 16 Pro"), false);
});
