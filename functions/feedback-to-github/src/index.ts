import { randomBytes } from "node:crypto";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { onCall, HttpsError, type FunctionsErrorCode } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { logger } from "firebase-functions";
import { defineSecret, defineString } from "firebase-functions/params";
import { signAppStoreConnectJwt } from "./asc-jwt.js";
import { FeedbackFailure, handleFeedback, internalErrorFields } from "./feedback.js";
import { firestoreRateLimiter } from "./firestore.js";
import { createGitHubClient } from "./github.js";
import { deleteExpiredScreenshots, publicScreenshotURL, SCREENSHOT_PREFIX, type ScreenshotStore } from "./screenshot.js";
import { importTestFlightFeedback as runTestFlightImport } from "./testflight.js";
import { firestoreTestFlightLedger } from "./testflight-store.js";

initializeApp();

const githubToken = defineSecret("GITHUB_FEEDBACK_TOKEN");
const githubRepo = defineString("GITHUB_FEEDBACK_REPO");
const ascIssuerId = defineSecret("ASC_ISSUER_ID");
const ascKeyId = defineSecret("ASC_KEY_ID");
const ascPrivateKey = defineSecret("ASC_PRIVATE_KEY");
const ascAppId = defineString("ASC_APP_ID");

function httpsCode(code: FeedbackFailure["code"]): FunctionsErrorCode {
  switch (code) {
    case "app-check":
      return "failed-precondition";
    case "invalid":
      return "invalid-argument";
    case "rate-limited":
      return "resource-exhausted";
    case "misconfigured":
      return "failed-precondition";
    case "github":
      return "unavailable";
  }
}

/// Callable `feedbackToGithub`. App Check is required. The GitHub token is read from Secret Manager.
export const feedbackToGithub = onCall(
  {
    secrets: [githubToken],
    enforceAppCheck: true,
    consumeAppCheckToken: true,
  },
  async (request) => {
    try {
      const result = await handleFeedback({
        appCheckAppId: request.app?.appId ?? null,
        payload: request.data,
        repo: githubRepo.value(),
        token: githubToken.value(),
        now: Date.now(),
        limiter: firestoreRateLimiter(getFirestore()),
        github: createGitHubClient(fetch),
        screenshots: publicScreenshotStore(),
        randomHex: randomBytes(32).toString("hex"),
      });
      return { number: result.number, url: result.url };
    } catch (error) {
      if (error instanceof FeedbackFailure) {
        throw new HttpsError(httpsCode(error.code), error.code);
      }
      // Name and code only, plus a redacted message. Never the GitHub token or the request body.
      logger.error("feedbackToGithub failed", internalErrorFields(error));
      throw new HttpsError("internal", "feedback-failed");
    }
  },
);

function publicScreenshotStore(): ScreenshotStore {
  return {
    async savePublicJpeg(objectName, bytes) {
      const bucket = getStorage().bucket();
      const file = bucket.file(objectName);
      await file.save(bytes, {
        resumable: false,
        public: true,
        metadata: {
          contentType: "image/jpeg",
          cacheControl: "public, max-age=86400",
        },
      });
      return publicScreenshotURL(bucket.name, objectName);
    },
  };
}

/// Deletes feedback screenshots older than 90 days. Object names are not logged.
export const deleteOldFeedbackScreenshots = onSchedule(
  {
    schedule: "every 24 hours",
    timeoutSeconds: 300,
  },
  async () => {
    try {
      const bucket = getStorage().bucket();
      const [files] = await bucket.getFiles({ prefix: SCREENSHOT_PREFIX });
      const deleted = await deleteExpiredScreenshots(
        files.map((file) => ({
          name: file.name,
          timeCreated: file.metadata.timeCreated,
          delete: () => file.delete(),
        })),
        Date.now(),
      );
      logger.info("deleted old feedback screenshots", { deleted });
    } catch (error) {
      logger.error("deleteOldFeedbackScreenshots failed", internalErrorFields(error));
    }
  },
);

/// Every 30 minutes, files new TestFlight feedback as GitHub issues. Secrets are not logged.
export const importTestFlightFeedback = onSchedule(
  {
    schedule: "every 30 minutes",
    secrets: [githubToken, ascIssuerId, ascKeyId, ascPrivateKey],
    timeoutSeconds: 300,
  },
  async () => {
    const issuerId = ascIssuerId.value();
    const keyId = ascKeyId.value();
    const privateKeyPem = ascPrivateKey.value();
    try {
      await runTestFlightImport({
        issuerId,
        keyId,
        privateKeyPem,
        appId: ascAppId.value(),
        repo: githubRepo.value(),
        githubToken: githubToken.value(),
        now: Date.now(),
        ledger: firestoreTestFlightLedger(getFirestore()),
        fetchImpl: fetch,
        signJwt: (nowSeconds) => signAppStoreConnectJwt({ issuerId, keyId, privateKeyPem, nowSeconds }),
      });
    } catch (error) {
      logger.error("importTestFlightFeedback failed", internalErrorFields(error));
    }
  },
);
