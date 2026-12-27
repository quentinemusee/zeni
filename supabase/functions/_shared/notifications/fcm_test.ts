import { assert, assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import { FcmSender, parseServiceAccount } from "./fcm.ts";
import type { PushMessage } from "./push.ts";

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
const pem = `-----BEGIN PRIVATE KEY-----\n${
  btoa(String.fromCharCode(
    ...new Uint8Array(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey)),
  ))
}\n-----END PRIVATE KEY-----\n`;

const accountKey = {
  type: "service_account",
  project_id: "zeni-test",
  private_key_id: "key-1",
  private_key: pem,
  client_email: "push@zeni-test.iam.gserviceaccount.com",
};

const MESSAGE: PushMessage = {
  token: "phone-token",
  title: "Title",
  body: "Body",
  data: { notification_id: "n1", kind: "budget_threshold", space_id: "space-1" },
  urgent: false,
};

interface Call {
  url: string;
  authorization: string | null;
  body: unknown;
}

/** Google, answering each push with the next of [answers], then with success. */
function fakeGoogle(
  { answers = [], oauth }: {
    answers?: { status: number; body?: unknown }[];
    oauth?: { status: number; body?: unknown };
  } = {},
) {
  const calls: Call[] = [];
  let tokens = 0;
  let now = new Date("2026-12-26T10:00:00Z");
  const fetchFn = (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    const isForm = init?.body instanceof URLSearchParams;
    calls.push({
      url,
      authorization: new Headers(init?.headers).get("Authorization"),
      body: isForm
        ? Object.fromEntries(init.body as URLSearchParams)
        : JSON.parse(String(init?.body)),
    });
    const { status, body = {} } = isForm
      ? oauth ?? { status: 200, body: { access_token: `access-${++tokens}`, expires_in: 3599 } }
      : answers.shift() ?? { status: 200, body: { name: "projects/zeni-test/messages/1" } };
    return Promise.resolve(
      new Response(typeof body === "string" ? body : JSON.stringify(body), { status }),
    );
  };
  const sender = new FcmSender({
    serviceAccount: parseServiceAccount(JSON.stringify(accountKey)),
    fetch: fetchFn as typeof fetch,
    now: () => now,
  });
  return {
    sender,
    calls,
    pushes: () => calls.filter(({ url }) => url.endsWith("messages:send")),
    later: (seconds: number) => now = new Date(now.getTime() + seconds * 1000),
  };
}

function fcmError(status: number, code: string, message = "", violations?: string[]) {
  const details: unknown[] = [
    { "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: code },
  ];
  if (violations !== undefined) {
    details.unshift({
      "@type": "type.googleapis.com/google.rpc.BadRequest",
      fieldViolations: violations.map((field) => ({ field })),
    });
  }
  return { status, body: { error: { code: status, message, details } } };
}

/** An error of the Google API FCM is behind, about the project or the account. */
function googleError(status: number, code: string, reason?: string) {
  const details = reason === undefined ? undefined : [
    { "@type": "type.googleapis.com/google.rpc.ErrorInfo", reason, domain: "googleapis.com" },
  ];
  return {
    status,
    body: { error: { code: status, message: "About phone-token", status: code, details } },
  };
}

function decode(part: string): Uint8Array<ArrayBuffer> {
  const base64 = part.replace(/-/g, "+").replace(/_/g, "/");
  return Uint8Array.from(
    atob(base64 + "=".repeat((4 - base64.length % 4) % 4)),
    (char) => char.charCodeAt(0),
  );
}

Deno.test("a push carries its text, its data and the channel of the app", async () => {
  const { sender, pushes } = fakeGoogle();
  assertEquals(await sender.send(MESSAGE), "sent");
  assertEquals(pushes(), [{
    url: "https://fcm.googleapis.com/v1/projects/zeni-test/messages:send",
    authorization: "Bearer access-1",
    body: {
      message: {
        fid: "phone-token",
        notification: { title: "Title", body: "Body" },
        data: { notification_id: "n1", kind: "budget_threshold", space_id: "space-1" },
        android: {
          priority: "NORMAL",
          ttl: "86400s",
          notification: { channel_id: "alerts" },
        },
      },
    },
  }]);
});

Deno.test("an urgent push wakes the phone up", async () => {
  const { sender, pushes } = fakeGoogle();
  await sender.send({ ...MESSAGE, urgent: true });
  const { message } = pushes()[0].body as { message: { android: { priority: string } } };
  assertEquals(message.android.priority, "HIGH");
});

Deno.test("the access token is asked with a JWT signed by the service account", async () => {
  const { sender, calls } = fakeGoogle();
  await sender.prepare();
  assertEquals(calls.length, 1);
  assertEquals(calls[0].url, "https://oauth2.googleapis.com/token");
  const { grant_type, assertion } = calls[0].body as Record<string, string>;
  assertEquals(grant_type, "urn:ietf:params:oauth:grant-type:jwt-bearer");
  const [header, payload, signature] = assertion.split(".");
  const text = (part: string) => JSON.parse(new TextDecoder().decode(decode(part)));
  assertEquals(text(header), { typ: "JWT", alg: "RS256", kid: "key-1" });
  const issuedAt = Date.parse("2026-12-26T10:00:00Z") / 1000;
  assertEquals(text(payload), {
    iss: "push@zeni-test.iam.gserviceaccount.com",
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: issuedAt,
    exp: issuedAt + 3600,
  });
  assert(
    await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      keyPair.publicKey,
      decode(signature),
      new TextEncoder().encode(`${header}.${payload}`),
    ),
  );
});

Deno.test("the access token is kept while it lasts", async () => {
  const { sender, pushes, calls, later } = fakeGoogle();
  await sender.prepare();
  await sender.send(MESSAGE);
  later(3500);
  await sender.send(MESSAGE);
  assertEquals(calls.length, 3);
  later(60);
  await sender.send(MESSAGE);
  assertEquals(
    pushes().map(({ authorization }) => authorization),
    ["Bearer access-1", "Bearer access-1", "Bearer access-2"],
  );
});

Deno.test("an access token FCM refuses is not used again", async () => {
  const { sender, pushes } = fakeGoogle({ answers: [{ status: 401 }] });
  await assertRejects(() => sender.send(MESSAGE), Error, "FCM 401");
  assertEquals(await sender.send(MESSAGE), "sent");
  assertEquals(
    pushes().map(({ authorization }) => authorization),
    ["Bearer access-1", "Bearer access-2"],
  );
});

Deno.test("a phone FCM no longer knows is gone", async () => {
  const { sender } = fakeGoogle({
    answers: [
      fcmError(404, "UNREGISTERED", "Requested entity was not found."),
      fcmError(
        400,
        "INVALID_ARGUMENT",
        "The registration token is not a valid FCM registration token",
      ),
      fcmError(400, "INVALID_ARGUMENT", "Invalid Firebase Installation ID"),
      fcmError(400, "INVALID_ARGUMENT", "Request contains an invalid argument.", [
        "message.fid",
      ]),
    ],
  });
  for (let i = 0; i < 4; i++) assertEquals(await sender.send(MESSAGE), "gone");
});

Deno.test("any other error keeps the phone and names no one", async () => {
  const { sender } = fakeGoogle({
    answers: [
      fcmError(400, "INVALID_ARGUMENT", "Invalid value for phone-token", ["message.data[0]"]),
      // A service account of another project must not cost every registration.
      fcmError(403, "SENDER_ID_MISMATCH", "SenderId mismatch"),
      fcmError(429, "QUOTA_EXCEEDED"),
      googleError(403, "PERMISSION_DENIED", "SERVICE_DISABLED"),
      googleError(404, "NOT_FOUND"),
      { status: 502, body: "<html>phone-token</html>" },
    ],
  });
  const errors: string[] = [];
  for (let i = 0; i < 6; i++) {
    errors.push((await assertRejects(() => sender.send(MESSAGE), Error)).message);
  }
  assertEquals(errors, [
    "FCM 400 INVALID_ARGUMENT",
    "FCM 403 SENDER_ID_MISMATCH",
    "FCM 429 QUOTA_EXCEEDED",
    "FCM 403 SERVICE_DISABLED",
    "FCM 404 NOT_FOUND",
    "FCM 502",
  ]);
});

Deno.test("nothing can be sent when Google refuses the service account", async () => {
  for (
    const [oauth, message] of [
      [
        { status: 400, body: { error: "invalid_grant", error_description: "Bad signature" } },
        "Google OAuth 400 invalid_grant",
      ],
      [{ status: 503, body: "Unavailable" }, "Google OAuth 503"],
      [{ status: 200, body: {} }, "Google OAuth 200"],
    ] as const
  ) {
    const { sender, pushes } = fakeGoogle({ oauth });
    assertEquals((await assertRejects(() => sender.prepare(), Error)).message, message);
    await assertRejects(() => sender.send(MESSAGE), Error, message);
    assertEquals(pushes(), []);
  }
});

Deno.test("a service account is read without ever being shown", () => {
  assertEquals(parseServiceAccount(JSON.stringify(accountKey)), {
    projectId: "zeni-test",
    clientEmail: "push@zeni-test.iam.gserviceaccount.com",
    privateKeyPem: pem,
    privateKeyId: "key-1",
  });
  const { private_key_id: _, ...anonymousKey } = accountKey;
  assertEquals(parseServiceAccount(JSON.stringify(anonymousKey)).privateKeyId, null);
  const { project_id: __, ...incomplete } = accountKey;
  for (const text of ["super-secret", '{"private_key": "super-secret', "null", "[]", "42"]) {
    assertThrows(() => parseServiceAccount(text), Error, "is not a JSON key from Google Cloud");
  }
  const error = assertThrows(() => parseServiceAccount(JSON.stringify(incomplete)), Error);
  assertEquals(error.message, "The service account is not a JSON key from Google Cloud");
});
