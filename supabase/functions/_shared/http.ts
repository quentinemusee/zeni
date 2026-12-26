/** HTTP helpers shared by the Edge Functions. */

import { BankProviderError } from "./bank/provider.ts";
import { SyncLimitError } from "./bank/sync.ts";

/** An error answered to the client as `{ "error": code }`. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
  ) {
    super(code);
    this.name = "HttpError";
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const PROVIDER_STATUS: Record<BankProviderError["code"], number> = {
  session_expired: 409,
  rate_limited: 429,
  psu_headers_missing: 502,
  consent_rejected: 403,
  invalid_request: 400,
  unavailable: 502,
  unexpected: 500,
};

/** Maps any error to a JSON error response; logs unexpected ones. */
export function errorResponse(error: unknown): Response {
  if (error instanceof HttpError) return json({ error: error.code }, error.status);
  if (error instanceof SyncLimitError) return json({ error: "rate_limited" }, 429);
  if (error instanceof BankProviderError) {
    if (error.code === "unexpected") console.error(error);
    return json({ error: error.code }, PROVIDER_STATUS[error.code]);
  }
  console.error(error);
  return json({ error: "unexpected" }, 500);
}

/** Wraps a handler: POST only, errors turned into JSON responses. */
export function handler(
  serve: (request: Request) => Promise<Response>,
): (request: Request) => Promise<Response> {
  return async (request) => {
    if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
    try {
      return await serve(request);
    } catch (error) {
      return errorResponse(error);
    }
  };
}

/** Reads a JSON object body, or fails with 400. */
export async function readBody(request: Request): Promise<Record<string, unknown>> {
  let body: unknown;
  try {
    const text = await request.text();
    body = text.length === 0 ? {} : JSON.parse(text);
  } catch {
    throw new HttpError(400, "invalid_request");
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    throw new HttpError(400, "invalid_request");
  }
  return body as Record<string, unknown>;
}

export function requireString(
  body: Record<string, unknown>,
  key: string,
  pattern?: RegExp,
): string {
  const value = body[key];
  if (typeof value !== "string" || value.length === 0 || value.length > 512) {
    throw new HttpError(400, "invalid_request");
  }
  if (pattern !== undefined && !pattern.test(value)) {
    throw new HttpError(400, "invalid_request");
  }
  return value;
}

export function optionalString(
  body: Record<string, unknown>,
  key: string,
  pattern?: RegExp,
): string | null {
  return body[key] === undefined || body[key] === null ? null : requireString(body, key, pattern);
}

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const COUNTRY = /^[A-Z]{2}$/;

/** Lets the scheduled jobs of the database in, or fails with 401. */
export function requireCronSecret(request: Request, expected: string | null): void {
  const secret = request.headers.get("x-cron-secret");
  if (secret === null || expected === null || !safeEqual(secret, expected)) {
    throw new HttpError(401, "unauthorized");
  }
}

/** Compares two secrets in constant time. */
export function safeEqual(a: string, b: string): boolean {
  const left = new TextEncoder().encode(a);
  const right = new TextEncoder().encode(b);
  let difference = left.length ^ right.length;
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    difference |= (left[i] ?? 0) ^ (right[i] ?? 0);
  }
  return difference === 0;
}
