import { assertEquals } from "jsr:@std/assert@1";
import { psuHeadersFrom } from "./psu.ts";

Deno.test("psuHeadersFrom forwards the user's client headers", () => {
  const request = new Request("https://example.test", {
    headers: {
      "x-forwarded-for": "203.0.113.7, 10.0.0.1",
      "user-agent": "Dart/3.14 (dart:io)",
      "accept-language": "fr-FR",
    },
  });
  assertEquals(psuHeadersFrom(request), {
    "Psu-Ip-Address": "203.0.113.7",
    "Psu-User-Agent": "Dart/3.14 (dart:io)",
    "Psu-Accept-language": "fr-FR",
  });
});

Deno.test("psuHeadersFrom needs the client IP", () => {
  assertEquals(psuHeadersFrom(new Request("https://example.test")), null);
});
