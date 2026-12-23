// Stripe calls this when somebody subscribes, renews or stops. There is no
// login: the signature proves who is calling.
import { createClient } from "npm:@supabase/supabase-js@2";
import { changeOf, signed } from "./core.ts";

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

Deno.serve(async (request) => {
  const body = await request.text();
  const { data, error: unread } = await db.from("server_secrets")
    .select("value").eq("name", "stripe_webhook").maybeSingle();
  if (unread) return new Response("failed", { status: 500 });
  const secret = data?.value ?? "";
  const header = request.headers.get("stripe-signature") ?? "";
  if (!signed(body, header, secret)) {
    return new Response("bad signature", { status: 400 });
  }
  const change = changeOf(JSON.parse(body));
  if (!change) return new Response("not ours");
  const { type, ...values } = change;
  const { error } = await db.rpc(`stripe_${type}`, values);
  if (error) {
    // Stripe tries again for days.
    console.error(error.message);
    return new Response("failed", { status: 500 });
  }
  return new Response("ok");
});
