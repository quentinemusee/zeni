import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { logsOf } from "../testing.ts";
import {
  type ClaimedNotification,
  type Outbox,
  type PushMessage,
  pushNotifications,
  type PushSender,
} from "./push.ts";
import type { NotificationContent } from "./texts.ts";

/** Hands out the batches it was given, one per claim. */
class FakeOutbox implements Outbox {
  claims = 0;
  readonly forgotten: string[][] = [];

  constructor(private readonly batches: ClaimedNotification[][]) {}

  claim(): Promise<ClaimedNotification[]> {
    this.claims++;
    return Promise.resolve(this.batches.shift() ?? []);
  }

  forgetDevices(tokens: string[]): Promise<void> {
    this.forgotten.push(tokens);
    return Promise.resolve();
  }
}

class FakeSender implements PushSender {
  readonly sent: PushMessage[] = [];

  constructor(private readonly answers: Record<string, "gone" | Error> = {}) {}

  prepare(): Promise<void> {
    return Promise.resolve();
  }

  send(message: PushMessage): Promise<"sent" | "gone"> {
    const answer = this.answers[message.token];
    if (answer instanceof Error) return Promise.reject(answer);
    if (answer === "gone") return Promise.resolve(answer);
    this.sent.push(message);
    return Promise.resolve("sent");
  }
}

function subscription(
  id: string,
  devices: ClaimedNotification["devices"],
  overrides: Partial<NotificationContent<"new_subscription">> = {},
): ClaimedNotification {
  return {
    id,
    kind: "new_subscription",
    space_id: "space-1",
    payload: {
      transaction_id: "transaction-1",
      label: "NETFLIX",
      amount_cents: -1349,
      currency: "EUR",
    },
    space_name: null,
    category_key: null,
    category_name: null,
    discreet: false,
    devices,
    ...overrides,
  };
}

Deno.test("a notification goes to every phone, in its language", async () => {
  const outbox = new FakeOutbox([[
    subscription("n1", [{ token: "phone", locale: "fr" }, { token: "tablet", locale: "en" }]),
  ]]);
  const sender = new FakeSender();
  assertEquals(await pushNotifications(outbox, sender), { sent: 2, failed: 0 });
  const data = { notification_id: "n1", kind: "new_subscription", space_id: "space-1" };
  assertEquals(sender.sent, [
    {
      token: "phone",
      title: "Nouvel abonnement détecté",
      body: "NETFLIX : 13,49\u00a0€ par mois",
      data,
      urgent: false,
    },
    {
      token: "tablet",
      title: "New subscription detected",
      body: "NETFLIX: €13.49 per month",
      data,
      urgent: false,
    },
  ]);
  assertEquals(outbox.forgotten, []);
});

Deno.test("a discreet notification carries no amount", async () => {
  const outbox = new FakeOutbox([[
    subscription("n1", [{ token: "phone", locale: "fr" }], { discreet: true }),
  ]]);
  const sender = new FakeSender();
  await pushNotifications(outbox, sender);
  assertEquals(sender.sent[0].body, "NETFLIX");
  assertEquals(JSON.stringify(sender.sent).includes("13"), false);
});

Deno.test("only a request that waits for an answer is urgent", async () => {
  const devices = [{ token: "phone", locale: "en" as const }];
  const request = { request_id: "r1", request_kind: "budget" as const, author_name: "Emily" };
  const base = { space_id: "space-1", space_name: "Home", category_key: null, category_name: null };
  const outbox = new FakeOutbox([[
    { id: "n1", kind: "change_request", payload: request, discreet: false, devices, ...base },
    { id: "n2", kind: "change_applied", payload: request, discreet: false, devices, ...base },
  ]]);
  const sender = new FakeSender();
  await pushNotifications(outbox, sender);
  assertEquals(sender.sent.map(({ data, urgent }) => [data.kind, urgent]), [
    ["change_request", true],
    ["change_applied", false],
  ]);
});

Deno.test("a notification about no space has no space in its data", async () => {
  const outbox = new FakeOutbox([[{
    id: "n1",
    kind: "consent_expiring",
    space_id: null,
    payload: {
      connection_id: "connection-1",
      institution_name: "BoursoBank",
      expires_at: "2026-12-29T10:00:00Z",
      days_left: 3,
    },
    space_name: null,
    category_key: null,
    category_name: null,
    discreet: false,
    devices: [{ token: "phone", locale: "en" }],
  }]]);
  const sender = new FakeSender();
  await pushNotifications(outbox, sender);
  assertEquals(sender.sent[0].data, { notification_id: "n1", kind: "consent_expiring" });
});

Deno.test("claims until nothing is left", async () => {
  const devices = [{ token: "phone", locale: "fr" as const }];
  const outbox = new FakeOutbox([
    [subscription("n1", devices), subscription("n2", devices)],
    [subscription("n3", [])],
    [subscription("n4", devices)],
  ]);
  const sender = new FakeSender();
  assertEquals(await pushNotifications(outbox, sender), { sent: 3, failed: 0 });
  assertEquals(sender.sent.map(({ data }) => data.notification_id), ["n1", "n2", "n4"]);
  assertEquals(outbox.claims, 4);
});

Deno.test("phones without the app are forgotten", async () => {
  const outbox = new FakeOutbox([
    [
      subscription("n1", [{ token: "old", locale: "fr" }, { token: "new", locale: "fr" }]),
      subscription("n2", [{ token: "older", locale: "en" }]),
    ],
  ]);
  const sender = new FakeSender({ old: "gone", older: "gone" });
  assertEquals(await pushNotifications(outbox, sender), { sent: 1, failed: 0 });
  assertEquals(outbox.forgotten, [["old", "older"]]);
});

Deno.test("a push that fails stops no other and says nothing of the user", async () => {
  const phone = { token: "phone", locale: "fr" as const };
  const unreadable = { ...subscription("n1", [phone]), payload: {} } as ClaimedNotification;
  const outbox = new FakeOutbox([
    [unreadable, subscription("n2", [{ token: "secret-token", locale: "fr" }, phone])],
    [subscription("n3", [phone])],
  ]);
  const sender = new FakeSender({ "secret-token": new Error("FCM 503 UNAVAILABLE") });
  let report;
  const errors = await logsOf(async () => report = await pushNotifications(outbox, sender));
  assertEquals(report, { sent: 2, failed: 2 });
  assertEquals(sender.sent.map(({ data }) => data.notification_id), ["n2", "n3"]);
  assertEquals(outbox.forgotten, []);
  assertEquals(errors.length, 2);
  assertEquals(errors[1], "Push failed: Error: FCM 503 UNAVAILABLE");
  assertEquals(/secret-token|NETFLIX|n1|n2/.test(errors.join()), false);
});

Deno.test("nothing is claimed when nothing can be sent", async () => {
  const outbox = new FakeOutbox([[subscription("n1", [{ token: "phone", locale: "fr" }])]]);
  const sender = new FakeSender();
  sender.prepare = () => Promise.reject(new Error("Google OAuth 503"));
  await assertRejects(() => pushNotifications(outbox, sender), Error, "Google OAuth 503");
  assertEquals(outbox.claims, 0);
});
