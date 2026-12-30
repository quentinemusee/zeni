import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { logsOf } from "../testing.ts";
import {
  closeOpenSessions,
  closeSession,
  errorCode,
  type OpenSessions,
  orClose,
  redeemCode,
} from "./consent.ts";
import { type Authorization, BankProviderError } from "./provider.ts";

const BNP = { name: "BNP Paribas", country: "FR", mark: null };

/** A provider whose code "code-1" opens "sess-1" at [institution]. */
function fakeProvider(
  institution: Authorization["institution"],
  { reachable = true, mark = null as string | null | Error } = {},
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
    sessionMark: (_sessionId: string) =>
      mark instanceof Error ? Promise.reject(mark) : Promise.resolve(mark),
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

/** The sessions kept for the daily job. */
class FakeSessions implements OpenSessions {
  constructor(readonly open: string[] = []) {}

  keepOpenSession(sessionId: string): Promise<void> {
    this.open.push(sessionId);
    return Promise.resolve();
  }
  claimOpenSessions() {
    return Promise.resolve(this.open.map((sessionId) => ({ id: `id-${sessionId}`, sessionId })));
  }
  forgetOpenSession(id: string): Promise<void> {
    this.open.splice(this.open.indexOf(id.replace("id-", "")), 1);
    return Promise.resolve();
  }
}

Deno.test("a code opens the session of the bank that was asked for", async () => {
  const provider = fakeProvider({ name: " bnp paribas", country: "fr" });
  const authorization = await redeemCode(provider, "code-1", BNP, new FakeSessions());
  assertEquals(authorization.sessionId, "sess-1");
  assertEquals(provider.revoked, []);
});

Deno.test("a code issued for another bank is refused, and its session closed", async () => {
  for (const other of [{ name: "Crédit Agricole", country: "FR" }, { ...BNP, country: "BE" }]) {
    const provider = fakeProvider(other);
    const error = await assertRejects(
      () => redeemCode(provider, "code-1", BNP, new FakeSessions()),
      BankProviderError,
    );
    assertEquals(error.code, "consent_rejected");
    assertEquals(provider.revoked, ["sess-1"]);
  }
});

Deno.test("a provider that does not name the bank is believed", async () => {
  const provider = fakeProvider(null);
  const authorization = await redeemCode(provider, "code-1", BNP, new FakeSessions());
  assertEquals(authorization.sessionId, "sess-1");
});

Deno.test("a code of the same bank issued for another request is refused", async () => {
  const provider = fakeProvider(BNP, { mark: "theirs" });
  const error = await assertRejects(
    () => redeemCode(provider, "code-1", { ...BNP, mark: "mine" }, new FakeSessions()),
    BankProviderError,
  );
  assertEquals(error.code, "consent_rejected");
  assertEquals(provider.revoked, ["sess-1"]);
});

Deno.test("the code of the request is accepted, and one that cannot be told", async () => {
  for (
    const [expected, given] of [
      ["mine", "mine"],
      // The provider gives no mark any more; a request older than the marks.
      ["mine", null],
      [null, "mine"],
    ]
  ) {
    const provider = fakeProvider(BNP, { mark: given });
    await redeemCode(provider, "code-1", { ...BNP, mark: expected }, new FakeSessions());
    assertEquals(provider.revoked, []);
  }
});

Deno.test("a session whose request cannot be read is closed", async () => {
  const provider = fakeProvider(BNP, { mark: new BankProviderError("unavailable", "503") });
  const error = await assertRejects(
    () => redeemCode(provider, "code-1", { ...BNP, mark: "mine" }, new FakeSessions()),
    BankProviderError,
  );
  assertEquals(error.code, "unavailable");
  assertEquals(provider.revoked, ["sess-1"]);
});

Deno.test("a session that could not be saved is closed", async () => {
  const provider = fakeProvider(BNP);
  const sessions = new FakeSessions();
  assertEquals(
    await orClose(provider, "sess-1", () => Promise.resolve("saved"), sessions),
    "saved",
  );
  assertEquals(provider.revoked, []);

  const error = await assertRejects(
    () => orClose(provider, "sess-1", () => Promise.reject(new Error("no database")), sessions),
    Error,
  );
  assertEquals(error.message, "no database");
  assertEquals(provider.revoked, ["sess-1"]);
  assertEquals(sessions.open, []);
});

Deno.test("a session that stays open is kept, and its id is not in the logs", async () => {
  const provider = fakeProvider(BNP, { reachable: false });
  const sessions = new FakeSessions();
  let closed = true;
  const logs = await logsOf(async () => {
    closed = await closeSession(provider, "secret-1", sessions);
    await assertRejects(() =>
      orClose(provider, "secret-2", () => Promise.reject(new Error("no")), sessions)
    );
  });
  assertEquals(closed, false);
  assertEquals(sessions.open, ["secret-1", "secret-2"]);
  assertEquals(logs, [
    "Could not revoke a session: TypeError",
    "Could not revoke an unsaved session: TypeError",
  ]);
});

Deno.test("a session that can be neither closed nor kept stops nothing", async () => {
  const sessions = new FakeSessions();
  sessions.keepOpenSession = () => Promise.reject(new Error("Database error PGRST202"));
  const logs = await logsOf(async () => {
    assertEquals(
      await closeSession(fakeProvider(BNP, { reachable: false }), "secret-1", sessions),
      false,
    );
  });
  assertEquals(logs, [
    "Could not revoke a session: TypeError",
    "Could not keep a session to close: Error",
  ]);
});

Deno.test("a session the bank closed already is not kept", async () => {
  const sessions = new FakeSessions();
  const provider = {
    revoke: () => Promise.reject(new BankProviderError("session_expired", "422")),
  };
  assertEquals(await closeSession(provider, "sess-1", sessions), true);
  assertEquals(sessions.open, []);
});

Deno.test("the daily job closes what it can and forgets it", async () => {
  const provider = fakeProvider(BNP);
  const revoke = provider.revoke;
  provider.revoke = (sessionId) =>
    sessionId === "stuck"
      ? Promise.reject(new BankProviderError("unavailable", "503"))
      : revoke(sessionId);
  const sessions = new FakeSessions(["a", "stuck", "b"]);
  const logs = await logsOf(() => closeOpenSessions(provider, sessions));
  assertEquals(provider.revoked, ["a", "b"]);
  // Kept once, not again: the database counts the attempts.
  assertEquals(sessions.open, ["stuck"]);
  assertEquals(logs, ["Could not revoke a session: unavailable"]);
});

Deno.test("the daily job survives a database without these sessions", async () => {
  const sessions = new FakeSessions();
  sessions.claimOpenSessions = () => Promise.reject(new Error("Database error PGRST202"));
  const logs = await logsOf(() => closeOpenSessions(fakeProvider(BNP), sessions));
  assertEquals(logs, ["Could not read the sessions to close: Error"]);
});

Deno.test("an error is written by its code or its kind", () => {
  assertEquals(errorCode(new BankProviderError("unavailable", "…/sessions/secret")), "unavailable");
  assertEquals(errorCode(new RangeError("secret")), "RangeError");
  assertEquals(errorCode("secret"), "error");
});
