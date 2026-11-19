import type { Firestore } from "firebase-admin/firestore";
import { BOOTSTRAP_DOC_ID, TESTFLIGHT_COLLECTION, type TestFlightLedger } from "./testflight.js";

/// Stores submission ids and issue numbers only. Comments, tokens, and keys are not stored.
export function firestoreTestFlightLedger(db: Firestore): TestFlightLedger {
  const collection = db.collection(TESTFLIGHT_COLLECTION);
  return {
    async bootstrapped() {
      const snapshot = await collection.doc(BOOTSTRAP_DOC_ID).get();
      return snapshot.exists && snapshot.get("bootstrapped") === true;
    },
    async markBootstrapped(now) {
      await collection.doc(BOOTSTRAP_DOC_ID).set({ bootstrapped: true, at: now });
    },
    async claim(id) {
      try {
        await collection.doc(id).create({ claimedAt: Date.now() });
        return true;
      } catch {
        return false;
      }
    },
    async finish(id, issueNumber, now) {
      await collection.doc(id).set({ issueNumber, recordedAt: now }, { merge: true });
    },
    async forget(id) {
      await collection.doc(id).delete();
    },
  };
}
