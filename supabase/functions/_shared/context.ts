/** Runtime wiring of the Edge Functions: Supabase client, user, provider. */

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import { EnableBankingProvider } from "./bank/enable_banking.ts";
import type { BankDataProvider } from "./bank/provider.ts";
import { HttpError } from "./http.ts";

function env(name: string): string | null {
  const value = Deno.env.get(name);
  return value === undefined || value.length === 0 ? null : value;
}

/** A client with the service role: bypasses RLS, only used server-side. */
export function adminClient(): SupabaseClient {
  const url = env("SUPABASE_URL");
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  if (url === null || key === null) throw new Error("Supabase environment is missing");
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** The id of the user whose JWT is in the Authorization header, or 401. */
export async function requireUser(admin: SupabaseClient, request: Request): Promise<string> {
  const match = /^Bearer (.+)$/.exec(request.headers.get("Authorization") ?? "");
  if (match === null) throw new HttpError(401, "unauthorized");
  const { data, error } = await admin.auth.getUser(match[1]);
  if (error !== null || data.user === null) throw new HttpError(401, "unauthorized");
  return data.user.id;
}

/** The configured provider, or 503 until the secrets are set. */
export function bankProvider(): BankDataProvider {
  const applicationId = env("ENABLE_BANKING_APP_ID");
  const privateKeyPem = env("ENABLE_BANKING_PRIVATE_KEY");
  if (applicationId === null || privateKeyPem === null) {
    throw new HttpError(503, "bank_not_configured");
  }
  return new EnableBankingProvider({ applicationId, privateKeyPem });
}

/** Where the bank sends the user back: the App Link page of the flavor. */
export function bankRedirectUrl(): string {
  const url = env("BANK_REDIRECT_URL");
  if (url === null) throw new HttpError(503, "bank_not_configured");
  return url;
}

export function cronSecret(): string | null {
  return env("BANK_SYNC_CRON_SECRET");
}
