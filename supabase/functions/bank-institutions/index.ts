/** Lists the banks of a country that the provider can connect. */

import { adminClient, bankProvider, requireUser } from "../_shared/context.ts";
import { COUNTRY, handler, json, optionalString, readBody } from "../_shared/http.ts";

Deno.serve(handler(async (request) => {
  await requireUser(adminClient(), request);
  const country = optionalString(await readBody(request), "country", COUNTRY) ?? "FR";
  const institutions = await bankProvider().listInstitutions(country);
  institutions.sort((a, b) => a.name.localeCompare(b.name, "fr"));
  return json({
    institutions: institutions.map((institution) => ({
      name: institution.name,
      country: institution.country,
      logo_url: institution.logoUrl,
    })),
  });
}));
