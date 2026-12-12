import { assert, assertEquals } from "jsr:@std/assert@1";
import { base64UrlEncode, importRsaPrivateKey, signJwt } from "./jwt.ts";

function toPem(label: string, der: ArrayBuffer): string {
  const base64 = btoa(String.fromCharCode(...new Uint8Array(der)));
  const lines = base64.match(/.{1,64}/g)!.join("\n");
  return `-----BEGIN ${label}-----\n${lines}\n-----END ${label}-----\n`;
}

function base64UrlDecode(text: string): Uint8Array<ArrayBuffer> {
  const base64 = text.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(base64 + "=".repeat((4 - (base64.length % 4)) % 4));
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

/** Extracts the PKCS#1 RSAPrivateKey from a PKCS#8 DER (OCTET STRING content). */
function pkcs8ToPkcs1(der: Uint8Array): Uint8Array {
  // SEQUENCE header, then version (3 bytes) and AlgorithmIdentifier (15 bytes).
  let offset = 1;
  offset += der[offset] & 0x80 ? 1 + (der[offset] & 0x7f) : 1;
  offset += 3 + 15;
  // OCTET STRING header.
  offset += 1;
  const lengthByte = der[offset];
  let length = lengthByte;
  offset += 1;
  if (lengthByte & 0x80) {
    length = 0;
    for (let i = 0; i < (lengthByte & 0x7f); i++) length = (length << 8) | der[offset++];
  }
  return der.slice(offset, offset + length);
}

const keyPair = await crypto.subtle.generateKey(
  {
    name: "RSASSA-PKCS1-v1_5",
    modulusLength: 2048,
    publicExponent: Uint8Array.of(1, 0, 1),
    hash: "SHA-256",
  },
  true,
  ["sign", "verify"],
);
const pkcs8 = await crypto.subtle.exportKey("pkcs8", keyPair.privateKey);

async function verify(token: string): Promise<boolean> {
  const [header, payload, signature] = token.split(".");
  return await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    keyPair.publicKey,
    base64UrlDecode(signature),
    new TextEncoder().encode(`${header}.${payload}`),
  );
}

Deno.test("signJwt produces a verifiable RS256 token", async () => {
  const key = await importRsaPrivateKey(toPem("PRIVATE KEY", pkcs8));
  const token = await signJwt(key, { kid: "app-id" }, { iss: "enablebanking.com" });
  const [header, payload] = token.split(".");
  assertEquals(
    JSON.parse(new TextDecoder().decode(base64UrlDecode(header))),
    { typ: "JWT", alg: "RS256", kid: "app-id" },
  );
  assertEquals(
    JSON.parse(new TextDecoder().decode(base64UrlDecode(payload))),
    { iss: "enablebanking.com" },
  );
  assert(await verify(token));
});

Deno.test("importRsaPrivateKey accepts PKCS#1 keys", async () => {
  const pkcs1 = pkcs8ToPkcs1(new Uint8Array(pkcs8));
  const key = await importRsaPrivateKey(toPem("RSA PRIVATE KEY", pkcs1.buffer as ArrayBuffer));
  assert(await verify(await signJwt(key, {}, { a: 1 })));
});

Deno.test("importRsaPrivateKey accepts escaped newlines", async () => {
  const pem = toPem("PRIVATE KEY", pkcs8).replace(/\n/g, "\\n");
  const key = await importRsaPrivateKey(pem);
  assert(await verify(await signJwt(key, {}, {})));
});

Deno.test("importRsaPrivateKey rejects text without a key", () => {
  let failed = false;
  try {
    importRsaPrivateKey("not a key");
  } catch {
    failed = true;
  }
  assert(failed);
});

Deno.test("base64UrlEncode has no padding or unsafe characters", () => {
  assertEquals(base64UrlEncode(Uint8Array.of(0xfb, 0xff)), "-_8");
});
