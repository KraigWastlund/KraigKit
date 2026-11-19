import assert from "node:assert/strict";
import { createVerify, generateKeyPairSync } from "node:crypto";
import test from "node:test";
import { signAppStoreConnectJwt } from "../src/asc-jwt.js";
import {
  BACKFILL_MS,
  buildTestFlightIssue,
  importTestFlightFeedback,
  memoryTestFlightLedger,
  parseSubmissions,
  screenshotMarkdown,
  type TestFlightItem,
} from "../src/testflight.js";

const issuer = "issuer-id-example";
const keyId = "KEYID123";
const appId = "1234567890";
const repo = "example/app";
const githubToken = "github_pat_" + "a".repeat(22);

function keys() {
  return generateKeyPairSync("ec", { namedCurve: "prime256v1" });
}

test("jwt is ES256 and does not contain the private key", () => {
  const pair = keys();
  const pem = pair.privateKey.export({ type: "pkcs8", format: "pem" }).toString();
  const now = 1_700_000_000;
  const jwt = signAppStoreConnectJwt({ issuerId: issuer, keyId, privateKeyPem: pem, nowSeconds: now });
  assert.equal(jwt.includes(pem), false);
  assert.equal(jwt.includes("BEGIN PRIVATE KEY"), false);
  const [headerPart, payloadPart, signaturePart] = jwt.split(".");
  const header = JSON.parse(Buffer.from(headerPart, "base64url").toString()) as { alg: string; kid: string };
  const payload = JSON.parse(Buffer.from(payloadPart, "base64url").toString()) as {
    iss: string;
    aud: string;
    iat: number;
    exp: number;
  };
  assert.equal(header.alg, "ES256");
  assert.equal(header.kid, keyId);
  assert.equal(payload.iss, issuer);
  assert.equal(payload.aud, "appstoreconnect-v1");
  assert.equal(payload.iat, now);
  assert.equal(payload.exp, now + 15 * 60);
  const verified = createVerify("sha256")
    .update(`${headerPart}.${payloadPart}`)
    .verify({ key: pair.publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(signaturePart, "base64url"));
  assert.equal(verified, true);
});

test("signed screenshot urls are not copied into markdown", () => {
  assert.equal(screenshotMarkdown("https://cdn.example.com/shot.png"), "![TestFlight screenshot](https://cdn.example.com/shot.png)");
  assert.equal(screenshotMarkdown("https://cdn.example.com/shot.png?token=sekret"), null);
  assert.equal(screenshotMarkdown("http://cdn.example.com/shot.png"), null);
});

test("parser reads comment build device and screenshots and skips email", () => {
  const parsed = parseSubmissions(
    {
      data: [
        {
          id: "shot1",
          attributes: {
            createdDate: "2026-11-18T00:00:00Z",
            comment: "Button stuck\nada@example.com",
            deviceModel: "iPhone17,2",
            osVersion: "18.1",
            email: "ada@example.com",
            screenshots: [{ url: "https://cdn.example.com/shot.png" }, { url: "https://cdn.example.com/a.png?signature=abc" }],
          },
          relationships: { build: { data: { type: "builds", id: "build-1" } } },
        },
      ],
      included: [{ type: "builds", id: "build-1", attributes: { version: "42" } }],
    },
    "screenshot",
  );
  assert.equal(parsed.items.length, 1);
  const item = parsed.items[0];
  assert.equal(item.build, "42");
  assert.equal(item.deviceModel, "iPhone17,2");
  assert.equal(item.screenshots.length, 2);
  const issue = buildTestFlightIssue(item);
  assert.equal(issue.body.includes("ada@example.com"), false);
  assert.equal(issue.body.includes("<redacted-email>"), true);
  assert.equal(issue.body.includes("https://cdn.example.com/shot.png"), true);
  assert.equal(issue.body.includes("signature="), false);
  assert.equal(issue.body.includes("signed"), true);
  assert.deepEqual(issue.labels, ["feedback", "testflight"]);
  assert.equal(issue.crashLabelWanted, false);
});

function item(id: string, createdAt: number, kind: TestFlightItem["kind"] = "screenshot"): TestFlightItem {
  return {
    id,
    kind,
    createdAt,
    comment: "Looks wrong",
    deviceModel: "iPhone",
    osVersion: "18",
    build: "9",
    screenshots: ["https://cdn.example.com/shot.png"],
  };
}

test("first run files only the last 7 days and a crash label can be missing", async () => {
  const now = Date.parse("2026-11-19T00:00:00Z");
  const recent = item("recent1", now - 60_000);
  const old = item("olditem1", now - BACKFILL_MS - 86_400_000);
  const crash = item("crash1", now - 120_000, "crash");
  const ledger = memoryTestFlightLedger();
  const posts: { labels?: string[]; body?: string }[] = [];
  let crashAttempt = 0;
  const fetchImpl: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url.includes("betaFeedbackScreenshotSubmissions")) {
      return Response.json({
        data: [
          {
            id: recent.id,
            attributes: {
              createdDate: new Date(recent.createdAt).toISOString(),
              comment: recent.comment,
              deviceModel: recent.deviceModel,
              osVersion: recent.osVersion,
              screenshots: [{ url: recent.screenshots[0] }],
            },
            relationships: { build: { data: { id: "b1", type: "builds" } } },
          },
          {
            id: old.id,
            attributes: {
              createdDate: new Date(old.createdAt).toISOString(),
              comment: old.comment,
              deviceModel: old.deviceModel,
              osVersion: old.osVersion,
            },
            relationships: { build: { data: { id: "b1", type: "builds" } } },
          },
        ],
        included: [{ type: "builds", id: "b1", attributes: { version: "9" } }],
      });
    }
    if (url.includes("betaFeedbackCrashSubmissions")) {
      return Response.json({
        data: [
          {
            id: crash.id,
            attributes: {
              createdDate: new Date(crash.createdAt).toISOString(),
              comment: "Crashed on launch",
              deviceModel: "iPhone",
              osVersion: "18",
              email: "person@example.com",
            },
            relationships: { build: { data: { id: "b1", type: "builds" } } },
          },
        ],
        included: [{ type: "builds", id: "b1", attributes: { version: "9" } }],
      });
    }
    const body = typeof init?.body === "string" ? init.body : "";
    const parsed = JSON.parse(body) as { labels?: string[]; body?: string };
    posts.push(parsed);
    assert.equal(body.includes(githubToken), false);
    assert.equal(JSON.stringify(init?.headers).includes("BEGIN PRIVATE KEY"), false);
    if (parsed.labels?.includes("crash")) {
      crashAttempt += 1;
      return new Response(JSON.stringify({ message: "Label crash does not exist" }), { status: 422 });
    }
    assert.equal(parsed.body?.includes("person@example.com"), false);
    return Response.json({ number: posts.length, html_url: `https://github.com/example/app/issues/${posts.length}` });
  };

  const first = await importTestFlightFeedback({
    issuerId: issuer,
    keyId,
    privateKeyPem: "not-sent-to-github",
    appId,
    repo,
    githubToken,
    now,
    ledger,
    fetchImpl,
    signJwt: () => "header.payload.signature",
  });
  assert.equal(first.filed, 2);
  assert.equal(first.crashLabelMissing, true);
  assert.equal(crashAttempt, 1);
  assert.equal(posts.some((post) => post.labels?.includes("crash")), true);
  assert.equal(posts.filter((post) => !post.labels?.includes("crash")).length, 2);
  assert.equal(posts.some((post) => post.body?.includes("crash label is not on this repo")), true);

  const second = await importTestFlightFeedback({
    issuerId: issuer,
    keyId,
    privateKeyPem: "not-sent-to-github",
    appId,
    repo,
    githubToken,
    now,
    ledger,
    fetchImpl,
    signJwt: () => "header.payload.signature",
  });
  assert.equal(second.filed, 0);
});
