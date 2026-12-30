import { assertEquals } from "jsr:@std/assert@1";
import { logsOf } from "../testing.ts";
import { type AlertStore, raiseAlerts } from "./alerts.ts";
import type { ClaimedNotification, PushSender } from "./push.ts";

const NOTIFICATION: ClaimedNotification = {
  id: "n1",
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
  devices: [{ token: "phone", locale: "fr" }],
};

/** A database where every evaluation gives rise to one notification. */
function fakes({ evaluation }: { evaluation?: Error } = {}) {
  const steps: string[] = [];
  let waiting: ClaimedNotification[] = [];
  const store: AlertStore = {
    evaluateAlerts(connectionIds) {
      steps.push(`evaluate ${connectionIds.join(", ")}`);
      if (evaluation !== undefined) return Promise.reject(evaluation);
      waiting = [NOTIFICATION];
      return Promise.resolve();
    },
    claim() {
      const claimed = waiting;
      waiting = [];
      return Promise.resolve(claimed);
    },
    release: () => Promise.resolve(),
    forgetDevices: () => Promise.resolve(),
  };
  const sender: PushSender = {
    prepare: () => Promise.resolve(),
    send(message) {
      steps.push(`push ${message.data.notification_id} to ${message.token}`);
      return Promise.resolve("sent");
    },
  };
  return { store, sender, steps };
}

Deno.test("alerts are evaluated once for all connections, then pushed", async () => {
  const { store, sender, steps } = fakes();
  await raiseAlerts(store, () => sender, ["c1", "c2"]);
  assertEquals(steps, ["evaluate c1, c2", "push n1 to phone"]);
});

Deno.test("nothing is evaluated when no connection was synced", async () => {
  const { store, sender, steps } = fakes();
  await raiseAlerts(store, () => sender, []);
  assertEquals(steps, []);
});

Deno.test("without a sender, the notifications wait", async () => {
  const { store, steps } = fakes();
  await raiseAlerts(store, () => null, ["c1"]);
  assertEquals(steps, ["evaluate c1"]);
  assertEquals(await store.claim(), [NOTIFICATION]);
});

Deno.test("a failure is logged and never reaches the sync", async () => {
  const broken = fakes({ evaluation: new Error("Database error 57014: timeout") });
  assertEquals(
    await logsOf(() => raiseAlerts(broken.store, () => broken.sender, ["c1"])),
    ["Alerts after a sync failed: Error: Database error 57014: timeout"],
  );
  assertEquals(broken.steps, ["evaluate c1"]);

  const { store } = fakes();
  const misconfigured = () => {
    throw new Error("The service account is not a JSON key from Google Cloud");
  };
  assertEquals(await logsOf(() => raiseAlerts(store, misconfigured, ["c1"])), [
    "Alerts after a sync failed: Error: The service account is not a JSON key from Google Cloud",
  ]);
});
