import { redact, isRepo, issueTitle } from "./feedback.js";
import { postGitHubIssue } from "./github.js";

export const TESTFLIGHT_COLLECTION = "testflightFeedback";
export const BOOTSTRAP_DOC_ID = "_state";
export const BACKFILL_MS = 7 * 24 * 60 * 60 * 1000;
const CRASH_LABEL = "crash";

export interface TestFlightLedger {
  bootstrapped(): Promise<boolean>;
  markBootstrapped(now: number): Promise<void>;
  claim(id: string): Promise<boolean>;
  finish(id: string, issueNumber: number, now: number): Promise<void>;
  forget(id: string): Promise<void>;
}

export function memoryTestFlightLedger(): TestFlightLedger {
  const docs = new Map<string, { issueNumber?: number }>();
  let bootstrapped = false;
  return {
    async bootstrapped() {
      return bootstrapped;
    },
    async markBootstrapped() {
      bootstrapped = true;
    },
    async claim(id) {
      if (docs.has(id)) return false;
      docs.set(id, {});
      return true;
    },
    async finish(id, issueNumber) {
      docs.set(id, { issueNumber });
    },
    async forget(id) {
      docs.delete(id);
    },
  };
}

export interface TestFlightItem {
  id: string;
  kind: "screenshot" | "crash";
  createdAt: number;
  comment: string;
  deviceModel: string;
  osVersion: string;
  build: string;
  screenshots: string[];
}

interface AscResource {
  id?: unknown;
  type?: unknown;
  attributes?: Record<string, unknown>;
  relationships?: Record<string, unknown>;
}

export function screenshotMarkdown(url: string): string | null {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  const query = parsed.search.toLowerCase();
  if (/(?:^|[?&])(?:token|signature|sig|key|jwt|auth|access_token)=/.test(query)) return null;
  if (parsed.href.includes("eyJ")) return null;
  return `![TestFlight screenshot](${parsed.href})`;
}

function stringAttr(attributes: Record<string, unknown> | undefined, key: string): string {
  const value = attributes?.[key];
  return typeof value === "string" ? value.trim() : "";
}

function screenshotUrls(attributes: Record<string, unknown> | undefined): string[] {
  const shots = attributes?.screenshots;
  if (!Array.isArray(shots)) return [];
  const urls: string[] = [];
  for (const shot of shots) {
    if (!shot || typeof shot !== "object") continue;
    const url = (shot as { url?: unknown }).url;
    if (typeof url === "string" && url.trim()) urls.push(url.trim());
  }
  return urls;
}

function includedBuilds(included: unknown): Map<string, string> {
  const versions = new Map<string, string>();
  if (!Array.isArray(included)) return versions;
  for (const entry of included) {
    if (!entry || typeof entry !== "object") continue;
    const resource = entry as AscResource;
    if (resource.type !== "builds" || typeof resource.id !== "string") continue;
    const version = stringAttr(resource.attributes, "version");
    if (version) versions.set(resource.id, version);
  }
  return versions;
}

function relationshipId(resource: AscResource, name: string): string {
  const relationship = resource.relationships?.[name];
  if (!relationship || typeof relationship !== "object") return "";
  const data = (relationship as { data?: unknown }).data;
  if (!data || typeof data !== "object") return "";
  const id = (data as { id?: unknown }).id;
  return typeof id === "string" ? id : "";
}

export function parseSubmissions(
  body: unknown,
  kind: TestFlightItem["kind"],
): { items: TestFlightItem[]; next: string | null } {
  if (!body || typeof body !== "object") return { items: [], next: null };
  const record = body as { data?: unknown; included?: unknown; links?: unknown };
  const builds = includedBuilds(record.included);
  const items: TestFlightItem[] = [];
  if (Array.isArray(record.data)) {
    for (const entry of record.data) {
      if (!entry || typeof entry !== "object") continue;
      const resource = entry as AscResource;
      if (typeof resource.id !== "string" || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,199}$/.test(resource.id)) continue;
      const created = Date.parse(stringAttr(resource.attributes, "createdDate"));
      if (!Number.isFinite(created)) continue;
      const buildId = relationshipId(resource, "build");
      items.push({
        id: resource.id.trim(),
        kind,
        createdAt: created,
        comment: stringAttr(resource.attributes, "comment"),
        deviceModel: stringAttr(resource.attributes, "deviceModel"),
        osVersion: stringAttr(resource.attributes, "osVersion"),
        build: buildId ? (builds.get(buildId) ?? "") : "",
        screenshots: kind === "screenshot" ? screenshotUrls(resource.attributes) : [],
      });
    }
  }
  const nextLink = record.links && typeof record.links === "object" ? (record.links as { next?: unknown }).next : null;
  return { items, next: typeof nextLink === "string" && nextLink.startsWith("https://") ? nextLink : null };
}

export function withinBackfill(createdAt: number, now: number, bootstrapped: boolean): boolean {
  if (bootstrapped) return true;
  return now - createdAt <= BACKFILL_MS;
}

export function buildTestFlightIssue(item: TestFlightItem): {
  title: string;
  body: string;
  labels: string[];
  crashLabelWanted: boolean;
} {
  const comment = redact(item.comment);
  const titleSource = comment || (item.kind === "crash" ? "TestFlight crash feedback" : "TestFlight screenshot feedback");
  const lines = [
    item.kind === "crash" ? "TestFlight crash feedback" : "TestFlight screenshot feedback",
    "",
    comment || "(no comment)",
    "",
    "## Device",
    `- Submitted: ${new Date(item.createdAt).toISOString()}`,
    `- Build: ${item.build || "unknown"}`,
    `- Device: ${item.deviceModel || "unknown"}`,
    `- OS: ${item.osVersion || "unknown"}`,
    `- Submission: ${item.id}`,
  ];
  const shots = item.screenshots.map(screenshotMarkdown);
  const visible = shots.filter((line): line is string => line !== null);
  const hidden = shots.length - visible.length;
  if (item.kind === "screenshot") {
    lines.push("", "## Screenshots");
    if (visible.length > 0) lines.push(...visible);
    if (hidden > 0) {
      lines.push("A screenshot URL was signed, so it is not copied here. It stays in App Store Connect.");
    }
    if (visible.length === 0 && hidden === 0) lines.push("No screenshot URL was included.");
  }
  if (item.kind === "crash") {
    lines.push("", "This submission is crash feedback.");
  }
  const body = lines.join("\n");
  return {
    title: issueTitle(titleSource),
    body,
    labels: ["feedback", "testflight"],
    crashLabelWanted: item.kind === "crash",
  };
}

export interface ImportTestFlightInput {
  issuerId: string;
  keyId: string;
  privateKeyPem: string;
  appId: string;
  repo: string;
  githubToken: string;
  now: number;
  ledger: TestFlightLedger;
  fetchImpl: typeof fetch;
  signJwt: (nowSeconds: number) => string;
}

export interface ImportTestFlightResult {
  filed: number;
  skipped: number;
  crashLabelMissing: boolean;
}

function listUrl(appId: string, kind: TestFlightItem["kind"]): string {
  const path = kind === "screenshot" ? "betaFeedbackScreenshotSubmissions" : "betaFeedbackCrashSubmissions";
  const fields =
    kind === "screenshot"
      ? "createdDate,comment,deviceModel,osVersion,screenshots"
      : "createdDate,comment,deviceModel,osVersion";
  const fieldName = kind === "screenshot" ? "betaFeedbackScreenshotSubmissions" : "betaFeedbackCrashSubmissions";
  return `https://api.appstoreconnect.apple.com/v1/apps/${appId}/${path}?include=build&fields[builds]=version&fields[${fieldName}]=${fields}&limit=200&sort=-createdDate`;
}

async function listKind(
  start: string,
  kind: TestFlightItem["kind"],
  jwt: string,
  fetchImpl: typeof fetch,
): Promise<TestFlightItem[]> {
  const items: TestFlightItem[] = [];
  let url: string | null = start;
  for (let page = 0; page < 10 && url; page += 1) {
    const response = await fetchImpl(url, {
      headers: { Authorization: `Bearer ${jwt}`, Accept: "application/json" },
    });
    if (!response.ok) {
      throw new Error(`asc list failed status ${response.status}`);
    }
    const body: unknown = await response.json();
    const parsed = parseSubmissions(body, kind);
    items.push(...parsed.items);
    url = parsed.next;
  }
  return items;
}

async function openIssue(
  fetchImpl: typeof fetch,
  token: string,
  repo: string,
  title: string,
  body: string,
  crashLabelWanted: boolean,
): Promise<{ url: string; number: number; crashLabelMissing: boolean }> {
  const base = ["feedback", "testflight"];
  const labels = crashLabelWanted ? [...base, CRASH_LABEL] : base;
  const first = await postGitHubIssue(fetchImpl, { token, repo, title, body, labels });
  if (first.number !== undefined && first.url) {
    return { url: first.url, number: first.number, crashLabelMissing: false };
  }
  if (crashLabelWanted && first.missingLabel) {
    const noted = `${body}\n\nThe crash label is not on this repo, so it was not applied.`;
    const second = await postGitHubIssue(fetchImpl, { token, repo, title, body: noted, labels: base });
    if (second.number !== undefined && second.url) {
      return { url: second.url, number: second.number, crashLabelMissing: true };
    }
  }
  throw new Error(`github issue failed status ${first.status}`);
}

/// Lists new TestFlight feedback and files GitHub issues. Secrets stay in the inputs and are not logged here.
export async function importTestFlightFeedback(input: ImportTestFlightInput): Promise<ImportTestFlightResult> {
  if (!input.issuerId.trim() || !input.keyId.trim() || !input.privateKeyPem.trim()) {
    throw new Error("asc secrets missing");
  }
  if (!/^[0-9]{1,20}$/.test(input.appId)) throw new Error("asc app id invalid");
  if (!isRepo(input.repo) || !input.githubToken.trim()) throw new Error("github config invalid");
  const bootstrapped = await input.ledger.bootstrapped();
  const jwt = input.signJwt(Math.floor(input.now / 1000));
  const screenshots = await listKind(listUrl(input.appId, "screenshot"), "screenshot", jwt, input.fetchImpl);
  const crashes = await listKind(listUrl(input.appId, "crash"), "crash", jwt, input.fetchImpl);
  let filed = 0;
  let skipped = 0;
  let crashLabelMissing = false;
  for (const item of [...screenshots, ...crashes]) {
    if (!withinBackfill(item.createdAt, input.now, bootstrapped)) {
      const claimedOld = await input.ledger.claim(item.id);
      if (claimedOld) await input.ledger.finish(item.id, 0, input.now);
      skipped += 1;
      continue;
    }
    const claimed = await input.ledger.claim(item.id);
    if (!claimed) {
      skipped += 1;
      continue;
    }
    const issue = buildTestFlightIssue(item);
    try {
      const opened = await openIssue(
        input.fetchImpl,
        input.githubToken,
        input.repo,
        issue.title,
        issue.body,
        issue.crashLabelWanted,
      );
      if (opened.crashLabelMissing) crashLabelMissing = true;
      await input.ledger.finish(item.id, opened.number, input.now);
      filed += 1;
    } catch (error) {
      await input.ledger.forget(item.id);
      throw error;
    }
  }
  if (!bootstrapped) await input.ledger.markBootstrapped(input.now);
  return { filed, skipped, crashLabelMissing };
}
