// The only place that sees the Pages' tokens: the app sends a token here once
// and from then on only asks for chats and sends messages.
import { createClient } from "npm:@supabase/supabase-js@2";
import * as meta from "./core.ts";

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

async function connect(user: string, token: unknown) {
  if (typeof token !== "string" || !/^[\w|.-]{20,1000}$/.test(token)) {
    throw new meta.MetaError("token", "not a token");
  }
  const pages = await meta.pagesOf(token);
  for (const p of pages) {
    await must(
      db.from("meta_pages").upsert({
        user_id: user,
        page_id: p.page_id,
        name: p.name,
        instagram: p.instagram,
      }, { onConflict: "user_id,page_id" }),
    );
    await must(
      db.from("meta_tokens").upsert({
        user_id: user,
        page_id: p.page_id,
        token: p.token,
      }),
    );
  }
  return { pages: pages.length };
}

async function pageOf(user: string, id: unknown): Promise<meta.Page> {
  const row = await must(
    db.from("meta_pages")
      .select("page_id,name,instagram,meta_tokens(token)")
      .eq("user_id", user).eq("page_id", String(id)).maybeSingle(),
  ) as any;
  const secret = Array.isArray(row?.meta_tokens)
    ? row.meta_tokens[0]
    : row?.meta_tokens;
  if (!secret) throw new meta.MetaError("token", "page is not linked");
  return { ...row, token: secret.token };
}

async function run(user: string, body: any) {
  if (body.action === "connect") return connect(user, body.token);
  const page = await pageOf(user, body.page);
  switch (body.action) {
    case "chats": {
      // One of the two failing must not hide the other.
      const platforms: meta.Platform[] = page.instagram
        ? ["messenger", "instagram"]
        : ["messenger"];
      const results = await Promise.allSettled(
        platforms.map((p) => meta.chats(page, p, body.deep === true)),
      );
      const problems = results.flatMap((r, i) =>
        r.status === "rejected"
          ? [{
            platform: platforms[i],
            code: r.reason.code ?? "other",
            message: String(r.reason.message),
          }]
          : []
      );
      return {
        chats: results.flatMap((r) => r.status === "fulfilled" ? r.value : []),
        problems,
      };
    }
    case "messages":
      return {
        messages: await meta.messages(page, body.chat, Number(body.count) || 40),
      };
    case "send":
      await meta.sendText(page, body.chat, String(body.text));
      return {};
    case "file": {
      const path = String(body.path);
      if (!path.startsWith(`${user}/`) || path.includes("..")) {
        throw new meta.MetaError("other", "not your file");
      }
      const { signedUrl } = (await must(
        db.storage.from("templates").createSignedUrl(path, 600, {
          download: String(body.name),
        }),
      ))!;
      await meta.sendFile(page, body.chat, signedUrl, String(body.mime));
      return {};
    }
    case "read":
      await meta.markSeen(page, body.chat);
      return {};
  }
  throw new meta.MetaError("other", "unknown action");
}

Deno.serve(async (request) => {
  const jwt = request.headers.get("Authorization")?.replace(/^Bearer /, "");
  const { data } = await db.auth.getUser(jwt ?? "");
  if (!data.user) return Response.json({ code: "login" }, { status: 401 });
  try {
    return Response.json(await run(data.user.id, await request.json()));
  } catch (e) {
    if (e instanceof meta.MetaError) {
      return Response.json({ code: e.code, message: e.message }, {
        status: 422,
      });
    }
    console.error(e);
    return Response.json({ code: "other", message: "server" }, { status: 500 });
  }
});
