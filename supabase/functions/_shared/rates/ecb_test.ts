import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import { fetchRates, parseRates } from "./ecb.ts";

const FILE = `<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01">
  <gesmes:subject>Reference rates</gesmes:subject>
  <Cube>
    <Cube time='2026-12-30'>
      <Cube currency='USD' rate='1.0597'/>
      <Cube currency='JPY' rate='172.23'/>
      <Cube currency='IDR' rate='19604.82'/>
    </Cube>
  </Cube>
</gesmes:Envelope>`;

const RATES = {
  publishedOn: "2026-12-30",
  rates: { USD: "1.0597", JPY: "172.23", IDR: "19604.82" },
};

Deno.test("reads the day and the rates, digit for digit", () => {
  assertEquals(parseRates(FILE), RATES);
  assertEquals(parseRates(FILE.replaceAll("'", '"')), RATES);
});

Deno.test("leaves out a line that is not a rate", () => {
  const odd = FILE.replace("172.23", "N/A").replace("19604.82", "0");
  assertEquals(parseRates(odd).rates, { USD: "1.0597" });
});

Deno.test("refuses a file without a day or without rates", () => {
  assertThrows(() => parseRates(FILE.replace("time=", "day=")));
  assertThrows(() => parseRates("<Cube time='2026-12-30'></Cube>"));
  assertThrows(() => parseRates("<html>Maintenance</html>"));
});

Deno.test("fetches the file, and fails with the bank", async () => {
  const answering = (body: string, status: number): typeof fetch => () =>
    Promise.resolve(new Response(body, { status }));
  assertEquals(await fetchRates(answering(FILE, 200)), RATES);
  await assertRejects(() => fetchRates(answering(FILE, 503)), Error, "503");
});
