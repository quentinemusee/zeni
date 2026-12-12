/**
 * PSU headers: they tell the bank that the user is using the app right now,
 * so the data fetch is not counted in its limit of unattended accesses
 * (four a day for many banks). They are sent only for syncs the user starts;
 * the nightly job sends none.
 */

export type PsuHeaders = Readonly<Record<string, string>>;

const FORWARDED: readonly [string, string][] = [
  ["user-agent", "Psu-User-Agent"],
  ["accept", "Psu-Accept"],
  ["accept-charset", "Psu-Accept-Charset"],
  ["accept-encoding", "Psu-Accept-Encoding"],
  ["accept-language", "Psu-Accept-language"],
  ["referer", "Psu-Referer"],
];

/** The PSU headers of the user's request, or null without a client IP. */
export function psuHeadersFrom(request: Request): PsuHeaders | null {
  const ip = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "";
  if (ip.length === 0) return null;
  const headers: Record<string, string> = { "Psu-Ip-Address": ip };
  for (const [from, to] of FORWARDED) {
    const value = request.headers.get(from)?.trim();
    if (value) headers[to] = value;
  }
  return headers;
}
