import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import test from "node:test";
import { APP, changeOf, signed } from "./core.ts";

test("only Stripe's own fresh signature is accepted", () => {
  const v1 = createHmac("sha256", "s").update("100.{}").digest("hex");
  assert.ok(signed("{}", `t=100,v1=${v1}`, "s", 120));
  assert.ok(!signed("{ }", `t=100,v1=${v1}`, "s", 120));
  assert.ok(!signed("{}", `t=100,v1=${v1}`, "s", 900));
  assert.ok(!signed("{}", `t=100,v1=${v1}`, "other", 120));
  assert.ok(!signed("{}", `t=100,v1=${v1}`, "", 120));
  assert.ok(!signed("{}", "", "s", 120));
  assert.ok(!signed("{}", "t=,v1=", "s", 0));
});

const metadata = { app: APP };
const user = "3f2b8a34-6a43-4f0e-9c1d-111111111111";
const subscription = (status: string, more = {}) => ({
  type: "customer.subscription.updated",
  created: 50,
  data: {
    object: {
      id: "sub_1",
      status,
      metadata,
      items: {
        data: [{
          current_period_start: 0,
          current_period_end: 31 * 86400,
          price: { recurring: { interval: "month" } },
        }],
      },
      ...more,
    },
  },
});

test("a checkout says whose subscription it is", () => {
  const event = (o: any) => ({
    type: "checkout.session.completed",
    data: { object: { subscription: "sub_1", client_reference_id: user, metadata, ...o } },
  });
  assert.deepEqual(changeOf(event({})), {
    type: "owner",
    subscription: "sub_1",
    owner: user,
  });
  assert.equal(changeOf(event({ metadata: {} })), null, "another product");
  assert.equal(changeOf(event({ client_reference_id: null })), null);
});

test("how long a subscription lasts", () => {
  const until = (s: string, more = {}) => (changeOf(subscription(s, more)) as any).until;
  assert.equal(until("active"), "1970-02-03T00:00:00.000Z");
  assert.equal(until("past_due"), "1970-01-08T00:00:00.000Z");
  for (const s of ["incomplete", "canceled", "unpaid"]) assert.equal(until(s), null);
  const ending = changeOf(subscription("active", { cancel_at_period_end: true })) as any;
  assert.equal(ending.renews, false);
  assert.equal(changeOf(subscription("active", { metadata: {} })), null);
});
