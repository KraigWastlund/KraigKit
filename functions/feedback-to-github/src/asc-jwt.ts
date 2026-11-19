import { sign } from "node:crypto";

const AUDIENCE = "appstoreconnect-v1";
const LIFETIME_SECONDS = 15 * 60;

function base64url(value: Buffer | string): string {
  const buffer = typeof value === "string" ? Buffer.from(value) : value;
  return buffer.toString("base64url");
}

/// ES256 JWT for the App Store Connect API. `privateKeyPem` is not copied into the token or returned.
export function signAppStoreConnectJwt(input: {
  issuerId: string;
  keyId: string;
  privateKeyPem: string;
  nowSeconds: number;
}): string {
  const header = base64url(JSON.stringify({ alg: "ES256", kid: input.keyId, typ: "JWT" }));
  const payload = base64url(
    JSON.stringify({
      iss: input.issuerId,
      iat: input.nowSeconds,
      exp: input.nowSeconds + LIFETIME_SECONDS,
      aud: AUDIENCE,
    }),
  );
  const signingInput = `${header}.${payload}`;
  const signature = sign("sha256", Buffer.from(signingInput), {
    key: input.privateKeyPem,
    dsaEncoding: "ieee-p1363",
  });
  return `${signingInput}.${base64url(signature)}`;
}
