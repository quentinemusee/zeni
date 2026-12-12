import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  currencyDigits,
  guessAccountKind,
  knownCurrency,
  maskIban,
  parseAmountToMinorUnits,
  pickBalance,
  pickExpectedBalance,
  sharedCurrency,
} from "./mapping.ts";

Deno.test("parseAmountToMinorUnits converts decimal strings exactly", () => {
  assertEquals(parseAmountToMinorUnits("1234.56", "EUR"), 123456);
  assertEquals(parseAmountToMinorUnits("-12.5", "EUR"), -1250);
  assertEquals(parseAmountToMinorUnits("+7", "EUR"), 700);
  assertEquals(parseAmountToMinorUnits(" 0.10 ", "EUR"), 10);
  assertEquals(parseAmountToMinorUnits("-0.00", "EUR"), 0);
  assertEquals(parseAmountToMinorUnits("0.29", "EUR"), 29);
  assertEquals(parseAmountToMinorUnits("1.100", "EUR"), 110);
  assertEquals(parseAmountToMinorUnits("1500", "JPY"), 1500);
  assertEquals(parseAmountToMinorUnits("1.234", "KWD"), 1234);
});

Deno.test("parseAmountToMinorUnits rejects malformed or lossy amounts", () => {
  assertThrows(() => parseAmountToMinorUnits("12,50", "EUR"));
  assertThrows(() => parseAmountToMinorUnits("abc", "EUR"));
  assertThrows(() => parseAmountToMinorUnits("1.005", "EUR"));
  assertThrows(() => parseAmountToMinorUnits("99999999999999999", "EUR"));
});

Deno.test("currencyDigits defaults to two", () => {
  assertEquals(currencyDigits("EUR"), 2);
  assertEquals(currencyDigits("JPY"), 0);
});

Deno.test("guessAccountKind uses names before the cash account type", () => {
  assertEquals(guessAccountKind("CACC", "Compte de dépôt"), "checking");
  assertEquals(guessAccountKind("SVGS", null), "savings");
  assertEquals(guessAccountKind("CACC", "LIVRET A"), "savings");
  assertEquals(guessAccountKind(null, "LDDS"), "savings");
  assertEquals(guessAccountKind(null, "Plan d'épargne logement"), "savings");
  assertEquals(guessAccountKind("SVGS", "Assurance-vie Boursorama Vie"), "investment");
  assertEquals(guessAccountKind(null, "PEA"), "investment");
  assertEquals(guessAccountKind(null, "Compte titres ordinaire"), "investment");
  assertEquals(guessAccountKind("OTHR", null), "checking");
  assertEquals(guessAccountKind(null), "checking");
});

Deno.test("maskIban keeps the country, check digits and last four", () => {
  assertEquals(maskIban("FR76 3000 6000 0112 3456 7890 189"), "FR76 •••• 0189");
  assertEquals(maskIban(null), null);
  assertEquals(maskIban("FR76"), null);
});

Deno.test("pickBalance prefers the booked balance", () => {
  const balance = (type: string) => ({ type, cents: 1, currency: "EUR", at: null });
  assertEquals(pickBalance([balance("ITAV"), balance("CLBD")])?.type, "CLBD");
  assertEquals(pickBalance([balance("XPCD"), balance("ITAV")])?.type, "XPCD");
  assertEquals(pickBalance([balance("WEIRD"), balance("OTHR")])?.type, "OTHR");
  assertEquals(pickBalance([balance("WEIRD")])?.type, "WEIRD");
  assertEquals(pickBalance([]), null);
});

Deno.test("knownCurrency drops missing and XXX codes", () => {
  assertEquals(knownCurrency("EUR"), "EUR");
  assertEquals(knownCurrency(" usd "), "USD");
  assertEquals(knownCurrency("XXX"), null);
  assertEquals(knownCurrency("EURO"), null);
  assertEquals(knownCurrency(null), null);
  assertEquals(knownCurrency(undefined), null);
});

Deno.test("sharedCurrency needs every amount to agree", () => {
  assertEquals(sharedCurrency(["EUR", "eur", "EUR"]), "EUR");
  assertEquals(sharedCurrency(["EUR", "USD"]), null);
  assertEquals(sharedCurrency(["EUR", "XXX"]), null);
  assertEquals(sharedCurrency([]), null);
});

Deno.test("pickExpectedBalance returns XPCD unless it is the chosen one", () => {
  const clbd = { type: "CLBD", cents: 100, currency: "EUR", at: null };
  const xpcd = { type: "XPCD", cents: 90, currency: "EUR", at: null };
  assertEquals(pickExpectedBalance([clbd, xpcd], clbd), xpcd);
  assertEquals(pickExpectedBalance([xpcd], xpcd), null);
  assertEquals(pickExpectedBalance([clbd], clbd), null);
});
