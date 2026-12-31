/** The euro reference rates the European Central Bank publishes each working day. */

const ECB_URL = "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml";
const TIMEOUT_MS = 15_000;

/** The rates of one day: how many units of each currency a euro is worth. */
export interface DailyRates {
  /** `YYYY-MM-DD`. */
  publishedOn: string;
  /** Decimal numbers as text: they never go through floating point. */
  rates: Record<string, string>;
}

/** Reads the file of the bank; throws when it does not look like one. */
export function parseRates(xml: string): DailyRates {
  const day = /<Cube\s+time=['"](\d{4}-\d{2}-\d{2})['"]/.exec(xml);
  const rates: Record<string, string> = {};
  const line = /<Cube\s+currency=['"]([A-Z]{3})['"]\s+rate=['"](\d{1,9}(?:\.\d{1,10})?)['"]/g;
  for (const [, currency, rate] of xml.matchAll(line)) {
    if (Number(rate) > 0) rates[currency] = rate;
  }
  if (day === null || Object.keys(rates).length === 0) {
    throw new Error("The file of the European Central Bank has no rates");
  }
  return { publishedOn: day[1], rates };
}

export async function fetchRates(get: typeof fetch = fetch): Promise<DailyRates> {
  const response = await get(ECB_URL, { signal: AbortSignal.timeout(TIMEOUT_MS) });
  const body = await response.text();
  if (!response.ok) throw new Error(`The European Central Bank answered ${response.status}`);
  return parseRates(body);
}
