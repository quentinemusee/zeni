/**
 * Saves the last reference rates of the European Central Bank. Called by the
 * database only (`x-cron-secret` header), twice a day. When it fails, the
 * rates of the day before stay, with their date.
 */

import { adminClient, cronSecret } from "../_shared/context.ts";
import { handler, json, requireCronSecret } from "../_shared/http.ts";
import { fetchRates } from "../_shared/rates/ecb.ts";
import { check } from "../_shared/supabase_store.ts";

Deno.serve(handler(async (request) => {
  requireCronSecret(request, cronSecret());
  const { publishedOn, rates } = await fetchRates();
  const saved = check(
    await adminClient().rpc("save_exchange_rates", {
      p_published_on: publishedOn,
      p_rates: rates,
    }),
  );
  return json({ published_on: publishedOn, saved });
}));
