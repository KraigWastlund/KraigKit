/** About 1.5 MB of decoded JPEG. */
export const MAX_SCREENSHOT_BYTES = 1_572_864;
export const SCREENSHOT_PREFIX = "feedback-screenshots/";
export const SCREENSHOT_MAX_AGE_MS = 90 * 24 * 60 * 60 * 1000;

export interface ScreenshotStore {
  savePublicJpeg(objectName: string, bytes: Buffer): Promise<string>;
}

export function jpegFromBase64(value: unknown): Buffer | null | "invalid" {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value !== "string") return "invalid";
  const cleaned = value.trim();
  if (!cleaned) return null;
  const maximumEncoded = Math.ceil((MAX_SCREENSHOT_BYTES * 4) / 3) + 8;
  if (cleaned.length > maximumEncoded) return "invalid";
  const bytes = Buffer.from(cleaned, "base64");
  if (bytes.length < 3 || bytes.length > MAX_SCREENSHOT_BYTES) return "invalid";
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) return "invalid";
  return bytes;
}

export function screenshotObjectName(randomHex: string): string | null {
  if (!/^[a-f0-9]{32,64}$/.test(randomHex)) return null;
  return `${SCREENSHOT_PREFIX}${randomHex}.jpg`;
}

/** Stable https URL. No query string, token, or signature. */
export function publicScreenshotURL(bucket: string, objectName: string): string {
  const safeBucket = bucket.trim();
  if (!safeBucket || safeBucket.includes("/") || safeBucket.includes("?")) return "";
  const encoded = objectName
    .split("/")
    .map((part) => encodeURIComponent(part))
    .join("/");
  return `https://storage.googleapis.com/${safeBucket}/${encoded}`;
}

export function feedbackScreenshotMarkdown(url: string): string | null {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.search) return null;
  if (parsed.href.includes("eyJ")) return null;
  return `![Screenshot](${parsed.href})`;
}

export function screenshotIsExpired(
  timeCreated: string | undefined,
  now: number,
  maxAgeMs = SCREENSHOT_MAX_AGE_MS,
): boolean {
  if (!timeCreated) return false;
  const created = Date.parse(timeCreated);
  if (!Number.isFinite(created)) return false;
  return now - created > maxAgeMs;
}

export async function deleteExpiredScreenshots(
  files: { name: string; timeCreated?: string; delete: () => Promise<unknown> }[],
  now: number,
): Promise<number> {
  let deleted = 0;
  for (const file of files) {
    if (!file.name.startsWith(SCREENSHOT_PREFIX)) continue;
    if (!screenshotIsExpired(file.timeCreated, now)) continue;
    await file.delete();
    deleted += 1;
  }
  return deleted;
}
