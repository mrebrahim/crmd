// The only place that sees the user's Gemini key: the app sends it here once,
// and from then on only asks for replies and transcripts.
import { createClient } from "npm:@supabase/supabase-js@2";
import * as ai from "./core.ts";

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

/** Throws on a failed query, so nothing goes on with missing data. */
async function must<T>(
  query: PromiseLike<{ data: T; error: { message: string } | null }>,
): Promise<T> {
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return data;
}

async function run(user: string, body: any) {
  if (body.action === "connect") {
    const key = String(body.key ?? "");
    if (!/^[\w.-]{20,200}$/.test(key)) throw new ai.AiError("key", "not a key");
    await ai.check(key);
    await must(db.from("ai_keys").upsert({ user_id: user, key }));
    return { linked: true };
  }
  if (body.action === "disconnect") {
    await must(db.from("ai_keys").delete().eq("user_id", user));
    return { linked: false };
  }
  const row = await must(
    db.from("ai_keys").select("key").eq("user_id", user).maybeSingle(),
  );
  if (body.action === "status") return { linked: !!row };
  if (!row) throw new ai.AiError("nokey", "no key yet");
  switch (body.action) {
    case "hear":
      return { text: await ai.hear(row.key, String(body.audio)) };
    case "read": {
      const path = String(body.path);
      if (!path.startsWith(`${user}/`) || path.includes("..")) {
        throw new ai.AiError("other", "not your file");
      }
      const file = (await must(db.storage.from("templates").download(path)))!;
      const bytes = new Uint8Array(await file.arrayBuffer());
      return { text: await ai.read(row.key, String(body.mime), bytes) };
    }
    case "suggest": {
      const [notes, templates] = await Promise.all([
        must(
          db.from("knowledge").select("title,body").eq("user_id", user)
            .order("created_at"),
        ),
        must(
          db.from("templates").select("title,body").eq("user_id", user)
            .not("body", "is", null).order("created_at"),
        ),
      ]);
      return await ai.suggest(
        row.key,
        [...notes, ...templates] as ai.Note[],
        String(body.customer),
        body.chat,
      );
    }
  }
  throw new ai.AiError("other", "unknown action");
}

Deno.serve(async (request) => {
  const jwt = request.headers.get("Authorization")?.replace(/^Bearer /, "");
  const { data } = await db.auth.getUser(jwt ?? "");
  if (!data.user) return Response.json({ code: "login" }, { status: 401 });
  try {
    return Response.json(await run(data.user.id, await request.json()));
  } catch (e) {
    if (e instanceof ai.AiError) {
      console.warn(`${e.code}: ${e.message}`);
      return Response.json({ code: e.code, message: e.message }, {
        status: 422,
      });
    }
    console.error(e);
    return Response.json({ code: "other", message: "server" }, { status: 500 });
  }
});
