import type { Firestore } from "firebase-admin/firestore";
import type { RateLimiter, RateLimitDecision } from "./feedback.js";

/// Stores only the hashed rate-limit key and hit timestamps. The GitHub token is not stored here.
export function firestoreRateLimiter(db: Firestore, max = 5, windowMs = 60 * 60 * 1000): RateLimiter {
  return {
    async take(key: string, now: number): Promise<RateLimitDecision> {
      const ref = db.collection("feedbackRateLimits").doc(key);
      return db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        const stored = snapshot.exists ? snapshot.get("hits") : [];
        const hits = Array.isArray(stored)
          ? stored.filter((stamp): stamp is number => typeof stamp === "number" && now - stamp < windowMs)
          : [];
        if (hits.length >= max) {
          const oldest = hits[0] ?? now;
          return { allowed: false, retryAfterMs: Math.max(0, windowMs - (now - oldest)) };
        }
        hits.push(now);
        transaction.set(ref, { hits });
        return { allowed: true, retryAfterMs: 0 };
      });
    },
  };
}
