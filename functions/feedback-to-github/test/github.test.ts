import assert from "node:assert/strict";
import test from "node:test";
import { FeedbackFailure } from "../src/feedback.js";
import { createGitHubClient } from "../src/github.js";

test("GitHub client posts labels and hides the token when the API fails", async () => {
  const seen: { url?: string; authorization?: string; body?: string } = {};
  const client = createGitHubClient(async (input, init) => {
    seen.url = String(input);
    seen.authorization = new Headers(init?.headers).get("Authorization") ?? undefined;
    seen.body = typeof init?.body === "string" ? init.body : undefined;
    return new Response("nope", { status: 500 });
  });
  const token = "test-token-value-not-a-real-secret";
  await assert.rejects(
    client.createIssue({
      token,
      repo: "example/app",
      title: "Hi",
      body: "Body",
      labels: ["feedback", "production"],
    }),
    (error: unknown) => {
      const text = error instanceof Error ? error.message : String(error);
      return error instanceof FeedbackFailure && error.code === "github" && !text.includes(token) && !String(error).includes(token);
    },
  );
  assert.equal(seen.url, "https://api.github.com/repos/example/app/issues");
  assert.equal(seen.authorization, `Bearer ${token}`);
  assert.equal(seen.url?.includes(token), false);
  const parsed = JSON.parse(seen.body ?? "{}") as { labels?: string[] };
  assert.deepEqual(parsed.labels, ["feedback", "production"]);
  assert.equal(parsed.labels?.includes("claude"), false);
});

test("GitHub client refuses a claude label before calling the network", async () => {
  let called = false;
  const client = createGitHubClient(async () => {
    called = true;
    return new Response("{}", { status: 201 });
  });
  await assert.rejects(
    client.createIssue({
      token: "test-token-value-not-a-real-secret",
      repo: "example/app",
      title: "Hi",
      body: "Body",
      labels: ["feedback", "claude"],
    }),
    (error: unknown) => error instanceof FeedbackFailure && error.code === "invalid",
  );
  assert.equal(called, false);
});
