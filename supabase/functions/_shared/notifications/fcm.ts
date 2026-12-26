/**
 * Firebase Cloud Messaging implementation of `PushSender` (HTTP v1 API).
 *
 * API reference: https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages
 * Requests carry a Google access token, given for a JWT signed with the key
 * of a service account (OAuth 2.0 JWT bearer flow) and kept while it lasts.
 * Errors say what FCM answered, never which phone or text it was about.
 */

import { importRsaPrivateKey, signJwt } from "../bank/jwt.ts";
import type { PushMessage, PushSender } from "./push.ts";

export const FCM_API = "https://fcm.googleapis.com";
export const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";

const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

/** The longest Google allows. */
const TOKEN_TTL_SECONDS = 3600;

const TIMEOUT_MS = 10_000;

/** The notification channel the app creates on Android. */
const ANDROID_CHANNEL = "alerts";

/** How long FCM keeps a push for a phone that is off: one day. */
const PUSH_TTL = "86400s";

export interface ServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKeyPem: string;
  privateKeyId: string | null;
}

export interface FcmOptions {
  serviceAccount: ServiceAccount;
  fetch?: typeof fetch;
  now?: () => Date;
}

/** Reads the JSON key of a service account. The error shows nothing of it. */
export function parseServiceAccount(json: string): ServiceAccount {
  let key: Record<string, unknown> | null = null;
  try {
    key = JSON.parse(json);
  } catch {
    // The error of JSON.parse quotes the text.
  }
  if (
    typeof key?.project_id !== "string" || typeof key.client_email !== "string" ||
    typeof key.private_key !== "string"
  ) {
    throw new Error("The service account is not a JSON key from Google Cloud");
  }
  return {
    projectId: key.project_id,
    clientEmail: key.client_email,
    privateKeyPem: key.private_key,
    privateKeyId: typeof key.private_key_id === "string" ? key.private_key_id : null,
  };
}

interface FcmErrorBody {
  error?: {
    message?: string;
    status?: string;
    details?: { errorCode?: string; reason?: string; fieldViolations?: { field?: string }[] }[];
  };
}

export class FcmSender implements PushSender {
  readonly #account: ServiceAccount;
  readonly #fetch: typeof fetch;
  readonly #now: () => Date;
  #key: Promise<CryptoKey> | null = null;
  #token: { value: string; expiresAt: number } | null = null;

  constructor(options: FcmOptions) {
    this.#account = options.serviceAccount;
    this.#fetch = options.fetch ?? fetch;
    this.#now = options.now ?? (() => new Date());
  }

  async prepare(): Promise<void> {
    await this.#accessToken();
  }

  async send(message: PushMessage): Promise<"sent" | "gone"> {
    const response = await this.#fetch(
      `${FCM_API}/v1/projects/${this.#account.projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${await this.#accessToken()}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message: toFcmMessage(message) }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      },
    );
    const body = await response.json().catch(() => null) as FcmErrorBody | null;
    if (response.ok) return "sent";
    if (response.status === 401) this.#token = null;
    const code = errorCode(body);
    if (code === "UNREGISTERED" || code === "INVALID_ARGUMENT" && isAboutToken(body)) {
      return "gone";
    }
    throw new Error(`FCM ${response.status} ${code}`.trim());
  }

  async #accessToken(): Promise<string> {
    const nowSeconds = Math.floor(this.#now().getTime() / 1000);
    if (this.#token !== null && this.#token.expiresAt - 60 > nowSeconds) {
      return this.#token.value;
    }
    this.#key ??= importRsaPrivateKey(this.#account.privateKeyPem);
    const assertion = await signJwt(
      await this.#key,
      this.#account.privateKeyId === null ? {} : { kid: this.#account.privateKeyId },
      {
        iss: this.#account.clientEmail,
        scope: FCM_SCOPE,
        aud: GOOGLE_TOKEN_URL,
        iat: nowSeconds,
        exp: nowSeconds + TOKEN_TTL_SECONDS,
      },
    );
    const response = await this.#fetch(GOOGLE_TOKEN_URL, {
      method: "POST",
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion,
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const body = await response.json().catch(() => null) as {
      access_token?: string;
      expires_in?: number;
      error?: string;
    } | null;
    if (!response.ok || body?.access_token === undefined) {
      throw new Error(`Google OAuth ${response.status} ${body?.error ?? ""}`.trim());
    }
    this.#token = {
      value: body.access_token,
      expiresAt: nowSeconds + (body.expires_in ?? 0),
    };
    return body.access_token;
  }
}

function toFcmMessage(message: PushMessage): Record<string, unknown> {
  return {
    // A registration token or, from newer versions of the SDK, a Firebase
    // installation id: this field takes both until apps have moved to `fid`.
    token: message.token,
    notification: { title: message.title, body: message.body },
    data: message.data,
    android: {
      priority: message.urgent ? "HIGH" : "NORMAL",
      ttl: PUSH_TTL,
      notification: { channel_id: ANDROID_CHANNEL },
    },
  };
}

/** The most precise code given: the one of FCM, else those of any Google API. */
function errorCode(body: FcmErrorBody | null): string {
  const details = body?.error?.details ?? [];
  return details.find((detail) => detail.errorCode !== undefined)?.errorCode ??
    details.find((detail) => detail.reason !== undefined)?.reason ??
    body?.error?.status ?? "";
}

/**
 * Whether FCM refused the token and not the rest of the message: a mistake in
 * a message must not cost every phone its registration.
 */
function isAboutToken(body: FcmErrorBody | null): boolean {
  const violations = body?.error?.details?.flatMap((detail) => detail.fieldViolations ?? []) ?? [];
  return violations.some((violation) => violation.field === "message.token") ||
    /registration token/i.test(body?.error?.message ?? "");
}
