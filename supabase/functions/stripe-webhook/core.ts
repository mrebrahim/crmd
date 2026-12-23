// What Stripe's messages mean for a user's plan. No storage in here:
// node --test supabase/functions/stripe-webhook/core.test.ts
import { createHmac, timingSafeEqual } from "node:crypto";
import { Buffer } from "node:buffer";

type Json = Record<string, any>;
/** Set on our payment links: the same Stripe account sells other things too. */
export const APP = "sales-crm";
const DAY = 86400;

/** Whether Stripe really sent this, in the last five minutes. */
export function signed(
  body: string,
  header: string,
  secret: string,
  now = Date.now() / 1000,
): boolean {
  const parts = header.split(",").map((p) => p.split("="));
  const t = parts.find(([k]) => k === "t")?.[1] ?? "";
  if (!secret || !(Math.abs(now - Number(t)) < 300)) return false;
  const good = createHmac("sha256", secret).update(`${t}.${body}`).digest();
  return parts.some(([k, v]) => {
    const given = Buffer.from(k === "v1" ? v ?? "" : "", "hex");
    return given.length === good.length && timingSafeEqual(given, good);
  });
}

export type Change =
  | { type: "owner"; subscription: string; owner: string }
  | {
    type: "state";
    subscription: string;
    plan: string;
    until: string | null;
    renews: boolean;
    event_at: string;
    first: boolean;
  };

const iso = (seconds: number) => new Date(seconds * 1000).toISOString();

/** What to write down, or null when the message is not about this app. */
export function changeOf(event: Json): Change | null {
  const o: Json = event.data?.object ?? {};
  if (o.metadata?.app !== APP) return null;
  if (event.type === "checkout.session.completed") {
    const owner = o.client_reference_id ?? "";
    if (!o.subscription || !/^[0-9a-f-]{36}$/i.test(owner)) return null;
    return {
      type: "owner",
      subscription: o.subscription.id ?? o.subscription,
      owner,
    };
  }
  if (!/^customer\.subscription\.(created|updated|deleted)$/.test(event.type)) {
    return null;
  }
  // Newer versions of the API moved the dates to the items.
  const item = o.items?.data?.[0] ?? {};
  const end = item.current_period_end ?? o.current_period_end;
  const start = item.current_period_start ?? o.current_period_start;
  // A few days of patience, as a renewal takes a while to be charged. One that
  // failed already counts as in its new period, so that goes by its start.
  const until = ["active", "trialing"].includes(o.status)
    ? end + 2 * DAY
    : o.status === "past_due"
    ? start + 7 * DAY
    : null;
  return {
    type: "state",
    subscription: o.id,
    plan: item.price?.recurring?.interval === "year" ? "year" : "month",
    until: until && iso(until),
    renews: until !== null && !o.cancel_at_period_end && !o.cancel_at,
    event_at: iso(event.created),
    first: event.type.endsWith("created"),
  };
}
