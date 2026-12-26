import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { HttpError, requireCronSecret } from "./http.ts";

function call(secret: string | null): Request {
  return new Request("https://project.supabase.co/functions/v1/notify", {
    method: "POST",
    headers: secret === null ? {} : { "x-cron-secret": secret },
  });
}

Deno.test("a scheduled job gets in with the secret only", () => {
  requireCronSecret(call("right"), "right");
  for (
    const [given, expected] of [
      ["wrong", "right"],
      ["right!", "right"],
      ["", "right"],
      [null, "right"],
      // Not configured yet: nobody gets in.
      ["right", null],
      [null, null],
    ]
  ) {
    const error = assertThrows(() => requireCronSecret(call(given), expected), HttpError);
    assertEquals([error.status, error.code], [401, "unauthorized"]);
  }
});
