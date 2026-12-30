import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { logsOf } from "../testing.ts";
import { closeSession, errorCode, orClose, redeemCode } from "./consent.ts";
import { type Authorization, BankProviderError } from "./provider.ts";

const BNP = { name: "BNP Paribas", country: "FR" };

/** A provider whose code "code-1" opens "sess-1" at [institution]. */
function fakeProvider(
  institution: Authorization["institution"],
  { reachable = true } = {},
) {
  const revoked: string[] = [];
  return {
    revoked,
    completeAuthorization: (code: string) =>
      Promise.resolve({
        sessionId: `sess-${code.split("-")[1]}`,
        consentExpiresAt: new Date("2027-06-10T10:00:00Z"),
        accounts: [],
        institution,
      }),
    revoke: (sessionId: string) => {
      if (!reachable) {
        // What Deno says of a request that did not leave.
        return Promise.reject(
          new TypeError(
            `error sending request for url (https://api.enablebanking.com/sessions/${sessionId})`,
          ),
        );
      }
      revoked.push(sessionId);
      return Promise.resolve();
    },
  };
}

Deno.test("a code opens the session of the bank that was asked for", async () => {
  const provider = fakeProvider({ name: " bnp paribas", country: "fr" });
  const authorization = await redeemCode(provider, "code-1", BNP);
  assertEquals(authorization.sessionId, "sess-1");
  assertEquals(provider.revoked, []);
});

Deno.test("a code issued for another bank is refused, and its session closed", async () => {
  for (const other of [{ name: "Crédit Agricole", country: "FR" }, { ...BNP, country: "BE" }]) {
    const provider = fakeProvider(other);
    const error = await assertRejects(
      () => redeemCode(provider, "code-1", BNP),
      BankProviderError,
    );
    assertEquals(error.code, "consent_rejected");
    assertEquals(provider.revoked, ["sess-1"]);
  }
});

Deno.test("a provider that does not name the bank is believed", async () => {
  const provider = fakeProvider(null);
  assertEquals((await redeemCode(provider, "code-1", BNP)).sessionId, "sess-1");
});

Deno.test("a session that could not be saved is closed", async () => {
  const provider = fakeProvider(BNP);
  assertEquals(await orClose(provider, "sess-1", () => Promise.resolve("saved")), "saved");
  assertEquals(provider.revoked, []);

  const error = await assertRejects(
    () => orClose(provider, "sess-1", () => Promise.reject(new Error("no database"))),
    Error,
  );
  assertEquals(error.message, "no database");
  assertEquals(provider.revoked, ["sess-1"]);
});

Deno.test("the id of a session that stays open is not written in the logs", async () => {
  const provider = fakeProvider(BNP, { reachable: false });
  let closed = true;
  const logs = await logsOf(async () => {
    closed = await closeSession(provider, "secret-session");
    await assertRejects(() =>
      orClose(provider, "secret-session", () => Promise.reject(new Error("no")))
    );
  });
  assertEquals(closed, false);
  assertEquals(logs, [
    "Could not revoke a session: TypeError",
    "Could not revoke an unsaved session: TypeError",
  ]);
});

Deno.test("an error is written by its code or its kind", () => {
  assertEquals(errorCode(new BankProviderError("unavailable", "…/sessions/secret")), "unavailable");
  assertEquals(errorCode(new RangeError("secret")), "RangeError");
  assertEquals(errorCode("secret"), "error");
});
