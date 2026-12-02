import { randomBytes } from "node:crypto";
import { marketingDeviceModel } from "./device-model.js";
import {
  feedbackScreenshotMarkdown,
  jpegFromBase64,
  screenshotObjectName,
  type ScreenshotStore,
} from "./screenshot.js";

export const FEEDBACK_LABEL = "feedback";
export const FORBIDDEN_LABEL = "claude";
export const CHANNELS = ["testflight", "production"] as const;
export type FeedbackChannel = (typeof CHANNELS)[number];

export class FeedbackFailure extends Error {
  readonly code: "app-check" | "invalid" | "rate-limited" | "misconfigured" | "github";

  constructor(code: FeedbackFailure["code"]) {
    super(code);
    this.name = "FeedbackFailure";
    this.code = code;
  }
}

export interface FeedbackLogLine {
  timestamp: string;
  level: string;
  category: string;
  message: string;
  source: string;
}

export interface ValidatedFeedback {
  message: string;
  logs: FeedbackLogLine[];
  appID: string;
  version: string;
  build: string;
  systemVersion: string;
  deviceModel: string;
  channel: FeedbackChannel;
  rateLimitKey: string;
  screenshot: Buffer | null;
}

export interface BuiltIssue {
  title: string;
  body: string;
  labels: string[];
}

export interface RateLimitDecision {
  allowed: boolean;
  retryAfterMs: number;
}

export interface RateLimiter {
  take(key: string, now: number): Promise<RateLimitDecision>;
}

export class MemoryRateLimiter implements RateLimiter {
  private readonly hits = new Map<string, number[]>();

  constructor(
    private readonly max = 5,
    private readonly windowMs = 60 * 60 * 1000,
  ) {}

  async take(key: string, now: number): Promise<RateLimitDecision> {
    const recent = (this.hits.get(key) ?? []).filter((stamp) => now - stamp < this.windowMs);
    if (recent.length >= this.max) {
      const retryAfterMs = Math.max(0, this.windowMs - (now - recent[0]));
      this.hits.set(key, recent);
      return { allowed: false, retryAfterMs };
    }
    recent.push(now);
    this.hits.set(key, recent);
    return { allowed: true, retryAfterMs: 0 };
  }
}

export interface GitHubIssueRequest {
  token: string;
  repo: string;
  title: string;
  body: string;
  labels: string[];
}

export interface GitHubIssueResult {
  number: number;
  url: string;
}

export interface GitHubIssues {
  createIssue(request: GitHubIssueRequest): Promise<GitHubIssueResult>;
}

const REPO_PATTERN = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/;

export function isRepo(value: string): boolean {
  return REPO_PATTERN.test(value);
}

export function labelsFor(channel: FeedbackChannel): string[] {
  const labels = [FEEDBACK_LABEL, channel].filter((label) => label !== FORBIDDEN_LABEL);
  if (labels.includes(FORBIDDEN_LABEL) || labels.length !== 2) {
    throw new FeedbackFailure("invalid");
  }
  return labels;
}

export function redact(value: string): string {
  return value
    .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, "<redacted-email>")
    .replace(/\bgithub_pat_[A-Za-z0-9_]{20,}\b/g, "<redacted-secret>")
    .replace(/\bgh[pousr]_[A-Za-z0-9]{20,}\b/g, "<redacted-secret>")
    .replace(/\bAIza[0-9A-Za-z_-]{35}\b/g, "<redacted-secret>");
}

export function escapeHtml(value: string): string {
  return value.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
}

function boundedString(value: unknown, maximum: number): string | undefined {
  if (typeof value !== "string") return undefined;
  const trimmed = value.trim();
  if (!trimmed || trimmed.length > maximum) return undefined;
  return trimmed;
}

export function validate(payload: unknown): ValidatedFeedback {
  if (!payload || typeof payload !== "object") throw new FeedbackFailure("invalid");
  const record = payload as Record<string, unknown>;
  const message = boundedString(record.message, 5000);
  const appID = boundedString(record.appID, 120);
  const version = boundedString(record.version, 120);
  const build = boundedString(record.build, 120);
  const systemVersion = boundedString(record.systemVersion, 120);
  const deviceModel = boundedString(record.deviceModel, 120);
  const rateLimitKey = boundedString(record.rateLimitKey, 80);
  const channel = record.channel;
  if (!message || !appID || !version || !build || !systemVersion || !deviceModel || !rateLimitKey) {
    throw new FeedbackFailure("invalid");
  }
  if (rateLimitKey.length < 8) throw new FeedbackFailure("invalid");
  if (channel !== "testflight" && channel !== "production") throw new FeedbackFailure("invalid");
  if (!Array.isArray(record.logs) || record.logs.length > 200) throw new FeedbackFailure("invalid");
  const screenshot = jpegFromBase64(record.screenshot);
  if (screenshot === "invalid") throw new FeedbackFailure("invalid");
  const logs: FeedbackLogLine[] = record.logs.map((entry) => {
    if (!entry || typeof entry !== "object") throw new FeedbackFailure("invalid");
    const line = entry as Record<string, unknown>;
    const timestamp = boundedString(line.timestamp, 40);
    const level = boundedString(line.level, 20);
    const category = boundedString(line.category, 80);
    const text = boundedString(line.message, 2000);
    const source = boundedString(line.source, 160);
    if (!timestamp || !level || !category || text === undefined || !source) {
      throw new FeedbackFailure("invalid");
    }
    return {
      timestamp,
      level,
      category,
      message: redact(text),
      source,
    };
  });
  return {
    message: redact(message),
    logs,
    appID,
    version,
    build,
    systemVersion,
    deviceModel,
    channel,
    rateLimitKey,
    screenshot,
  };
}

export function issueTitle(message: string): string {
  const first = message
    .split(/\r?\n/)
    .map((line) => line.trim())
    .find((line) => line.length > 0);
  const title = (first ?? "Feedback").replace(/\s+/g, " ").trim();
  if (!title) return "Feedback";
  return title.length > 100 ? `${title.slice(0, 97)}...` : title;
}

export function buildIssue(feedback: ValidatedFeedback, screenshotURL?: string | null): BuiltIssue {
  const message = escapeHtml(feedback.message);
  const image = screenshotURL ? feedbackScreenshotMarkdown(screenshotURL) : null;
  const logs = feedback.logs
    .map((line) =>
      escapeHtml(`${line.timestamp} ${line.level} ${line.category} ${line.source} ${line.message}`),
    )
    .join("\n");
  const body = [
    message,
    ...(image ? ["", image] : []),
    "",
    "## Device",
    `- App: ${escapeHtml(feedback.appID)}`,
    `- Version: ${escapeHtml(feedback.version)}`,
    `- Build: ${escapeHtml(feedback.build)}`,
    `- System: ${escapeHtml(feedback.systemVersion)}`,
    `- Model: ${escapeHtml(marketingDeviceModel(feedback.deviceModel))}`,
    `- Channel: ${feedback.channel}`,
    "",
    "<details>",
    "<summary>Recent logs</summary>",
    "",
    "```",
    logs,
    "```",
    "",
    "</details>",
    "",
  ].join("\n");
  return {
    title: issueTitle(feedback.message),
    body,
    labels: labelsFor(feedback.channel),
  };
}

/// Fields for an unexpected failure log. The message is redacted and capped.
/// Callers must not pass the request body or the GitHub token into `error`.
export function internalErrorFields(error: unknown): { name: string; code: string; message: string } {
  const name = error instanceof Error ? error.name : "unknown";
  let code = "";
  if (typeof error === "object" && error !== null && "code" in error) {
    const value = (error as { code?: unknown }).code;
    if (typeof value === "string" || typeof value === "number") code = String(value);
  }
  const raw = error instanceof Error ? error.message : "unknown";
  return { name, code, message: scrubLogText(raw).slice(0, 300) };
}

function scrubLogText(value: string): string {
  return redact(value)
    .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, "<redacted-secret>")
    .replace(/bearer\s+\S+/gi, "bearer <redacted-secret>")
    .replace(/\b(token|password|secret|key)=([^\s&]+)/gi, "$1=<redacted-secret>");
}

export async function sha256(value: string): Promise<string> {
  const data = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

export interface HandleFeedbackInput {
  appCheckAppId: string | null;
  payload: unknown;
  repo: string;
  token: string;
  now: number;
  limiter: RateLimiter;
  github: GitHubIssues;
  screenshots?: ScreenshotStore;
  randomHex?: string;
}

export async function handleFeedback(input: HandleFeedbackInput): Promise<GitHubIssueResult> {
  if (!input.appCheckAppId) throw new FeedbackFailure("app-check");
  if (!input.token.trim()) throw new FeedbackFailure("misconfigured");
  if (!isRepo(input.repo)) throw new FeedbackFailure("misconfigured");
  const feedback = validate(input.payload);
  const decision = await input.limiter.take(await sha256(feedback.rateLimitKey), input.now);
  if (!decision.allowed) throw new FeedbackFailure("rate-limited");
  let screenshotURL: string | null = null;
  if (feedback.screenshot && input.screenshots) {
    const objectName = screenshotObjectName(input.randomHex ?? randomBytes(32).toString("hex"));
    if (objectName) {
      try {
        screenshotURL = await input.screenshots.savePublicJpeg(objectName, feedback.screenshot);
      } catch {
        screenshotURL = null;
      }
    }
  }
  const issue = buildIssue(feedback, screenshotURL);
  if (issue.labels.includes(FORBIDDEN_LABEL) || issue.body.includes("rateLimitKey")) {
    throw new FeedbackFailure("invalid");
  }
  return input.github.createIssue({
    token: input.token,
    repo: input.repo,
    title: issue.title,
    body: issue.body,
    labels: issue.labels,
  });
}
