// The only place that sees the owner's ChatGPT or Gemini key, which works for every
// subscriber. The free plan is turned away here, whatever the app shows.
import { createClient } from "npm:@supabase/supabase-js@2";
import * as ai from "./core.ts";
import * as links from "./links.ts";
import { lookup } from "node:dns/promises";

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

/** Everything the user taught the assistant; ready messages count too. */
async function known(user: string) {
  const [about, notes, templates, questions] = await Promise.all([
    must(
      db.from("profiles").select("business,sector").eq("user_id", user)
        .maybeSingle(),
    ),
    must(
      db.from("knowledge").select("title,body").eq("user_id", user)
        .order("created_at"),
    ),
    must(
      db.from("templates").select("title,body").eq("user_id", user)
        .not("body", "is", null).order("created_at"),
    ),
    must(
      db.from("questions").select("question,answer,approved")
        .eq("user_id", user).order("created_at").order("id"),
    ),
  ]);
  return {
    about: about as ai.Business,
    notes: [...notes, ...templates] as ai.Note[],
    questions: questions as (ai.Question & { approved: boolean })[],
  };
}

type Start = { code?: string; key?: string; admin?: boolean };

/** Subscribers cannot do anything about the owner's key. */
const OWNERS = ["nokey", "key", "money"];

/** Counts what is asked against the plan and the monthly limit. */
async function run(user: string, body: any) {
  if (["status", "connect", "disconnect", "limit"].includes(body.action)) {
    return await settings(user, body);
  }
  const start = await must(db.rpc("ai_start", { who: user })) as Start;
  if (!start.key) {
    const code = start.code === "nokey" && !start.admin ? "down" : start.code!;
    throw new ai.AiError(code, "not started");
  }
  const key = new ai.Key(start.key);
  let trouble: string | null = null;
  try {
    return await answer(user, key, body);
  } catch (e) {
    if (e instanceof ai.AiError && OWNERS.includes(e.code)) {
      trouble = e.code;
      if (!start.admin) throw new ai.AiError("down", e.message);
    }
    throw e;
  } finally {
    const { error } = await db.rpc("ai_finish", {
      who: user,
      used: key.units,
      used_tokens: key.tokens,
      trouble,
    });
    if (error) console.error(error);
  }
}

/** The key and the limit are the owner's; others see what they have left. */
async function settings(user: string, body: any) {
  const state = async () => {
    const { key, ...rest } = await must(db.rpc("ai_state", { who: user })) as
      & Record<string, unknown>
      & { key?: string };
    return { ...rest, ...(key && { provider: ai.providerOf(key) }) };
  };
  const now = await state() as Record<string, unknown>;
  // "alone" tells the app that this server knows the rules for that.
  if (body.action === "status") return { ...now, alone: true };
  if (!now.admin) throw new ai.AiError("other", "not an admin");
  let change: Record<string, unknown>;
  if (body.action === "limit") {
    const monthly_limit = Number(body.limit);
    if (!Number.isInteger(monthly_limit) || monthly_limit < 1 || monthly_limit > 1000000) {
      throw new ai.AiError("other", "not a limit");
    }
    change = { monthly_limit };
  } else {
    let key: string | null = null;
    if (body.action === "connect") {
      key = String(body.key ?? "");
      if (!/^[\w.-]{20,300}$/.test(key)) throw new ai.AiError("key", "not a key");
      await ai.check(new ai.Key(key));
    }
    change = { key, problem: null };
  }
  await must(db.from("ai_settings").update(change).eq("id", true));
  return await state();
}

const customers = (body: any): ai.Person[] =>
  (body.people as ai.Person[]).slice(0, 80)
    .map((p) => ({ n: Number(p.n), text: String(p.text).slice(0, 1500) }));

async function answer(user: string, key: ai.Key, body: any) {
  switch (body.action) {
    case "hear":
      return { text: await ai.hear(key, String(body.audio)) };
    case "look":
      return {
        text: await ai.look(key, String(body.mime), String(body.data)),
      };
    case "read": {
      const path = String(body.path);
      if (!path.startsWith(`${user}/`) || path.includes("..")) {
        throw new ai.AiError("other", "not your file");
      }
      const file = (await must(db.storage.from("templates").download(path)))!;
      const bytes = new Uint8Array(await file.arrayBuffer());
      return { text: await ai.read(key, String(body.mime), bytes) };
    }
    case "leads":
      return {
        leads: await ai.leads(key, String(body.mime), String(body.data)),
      };
    case "find": {
      const people = customers(body);
      const ask = String(body.ask).trim().slice(0, 300);
      if (!ask || !people.length) throw new ai.AiError("other", "nothing to find");
      return { found: await ai.find(key, ask, people) };
    }
    case "sort": {
      const people = customers(body);
      if (!people.length) throw new ai.AiError("other", "nobody to sort");
      const about = await must(
        db.from("profiles").select("business,sector").eq("user_id", user)
          .maybeSingle(),
      ) as ai.Business;
      const have = (body.have as unknown[]).slice(0, 60).map((x) => String(x).slice(0, 60));
      return { groups: await ai.sort(key, about, have, people) };
    }
    case "suggest": {
      const { about, notes, questions } = await known(user);
      const alone = body.alone === true;
      const draft = await ai.suggest(
        key,
        about,
        notes,
        questions.filter((q) => q.approved),
        String(body.customer),
        body.chat,
        alone,
      );
      return alone ? { ...draft, alone } : draft;
    }
    case "coach": {
      const { about, notes, questions } = await known(user);
      const chat = (body.chat as ai.Line[]).slice(-80);
      const pages = await Promise.all(
        links.sent(chat).map(async (url) => ({ url, text: await links.open(url) })),
      );
      return await ai.coach(key, about, notes, questions.filter((q) => q.approved), {
        customer: String(body.customer),
        status: String(body.status),
        comments: (body.comments as unknown[]).slice(0, 10).map(String),
        now: String(body.now),
        chat,
        links: pages,
        ask: String(body.ask ?? "").slice(0, 2000),
        before: (body.before as ai.Turn[]).slice(-4),
      });
    }
    case "collect": {
      const { questions } = await known(user);
      const have = questions.map((q) => q.question);
      return { questions: await ai.collect(key, body.chats, have) };
    }
    case "imagine": {
      const { about, notes, questions } = await known(user);
      return {
        questions: await ai.imagine(
          key,
          about,
          notes,
          questions.filter((q) => q.approved),
          questions.map((q) => q.question),
        ),
      };
    }
  }
  throw new ai.AiError("other", "unknown action");
}

// Without this no link opens, and nothing else would say so.
lookup("example.com").catch((e) => console.error(`no DNS: ${e}`));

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
