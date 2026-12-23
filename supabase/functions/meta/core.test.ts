import assert from "node:assert/strict";
import { test } from "node:test";
import * as meta from "./core.ts";

const page = { page_id: "1", name: "P", instagram: "shop", token: "T" };
const now = new Date().toISOString();
let calls: { url: URL; init: any }[] = [];

function answer(...replies: any[]) {
  calls = [];
  globalThis.fetch = (async (url: string, init: any) => {
    calls.push({ url: new URL(url), init });
    const r = replies.shift();
    return new Response(JSON.stringify(r), { status: r.error ? 400 : 200 });
  }) as any;
}

test("chats: the customer is the one who is not the page", async () => {
  answer({
    data: [{
      updated_time: now,
      unread_count: 2,
      participants: { data: [{ id: "1", name: "P" }, { id: "9", name: "Mona" }] },
      messages: { data: [{ message: "hi", from: { id: "9" } }] },
    }, {
      updated_time: "2020-01-01T00:00:00+0000",
      participants: { data: [{ id: "8", name: "Old" }] },
    }],
  });
  const list = await meta.chats(page, "messenger", false);
  assert.equal(list.length, 1);
  assert.equal(list[0].id, "messenger:9");
  assert.equal(list[0].name, "Mona");
  assert.deepEqual(list[0].last, { fromMe: false, kind: "chat", text: "hi" });
  assert.equal(calls[0].init.headers.Authorization, "Bearer T");
  assert.ok(!calls[0].url.href.includes("T&") && !calls[0].url.searchParams.has("access_token"));
});

test("chats: Instagram goes by username, and deep follows the pages", async () => {
  const one = (id: string) => ({
    updated_time: now,
    participants: { data: [{ id: "77", username: "shop" }, { id, username: "u" + id }] },
    messages: { data: [{ message: "", from: { id: "77", username: "shop" }, attachments: { data: [{ image_data: { url: "x" } }] } }] },
  });
  answer({ data: [one("5")], paging: { next: "n", cursors: { after: "A" } } }, { data: [one("6")] });
  const list = await meta.chats(page, "instagram", true);
  assert.deepEqual(list.map((c) => c.id), ["instagram:5", "instagram:6"]);
  assert.deepEqual(list[0].last, { fromMe: true, kind: "image", text: null });
  assert.equal(calls[1].url.searchParams.get("after"), "A");
});

test("a Page that refuses is asked in other ways, then left alone", async () => {
  const no = { error: { code: 2, message: "An unexpected error has occurred." } };
  const chat = { id: "t_1", updated_time: now, participants: { data: [{ id: "9", name: "Mona" }] } };
  meta.remembered.clear();
  answer(no, no, no, no, { data: [{ id: "t_1", updated_time: now }] }, { t_1: chat });
  const [found] = await meta.chats(page, "messenger", true);
  assert.equal(found.name, "Mona");
  assert.equal(calls[5].url.searchParams.get("ids"), "t_1");
  // The way that worked comes first the next time.
  answer({ data: [chat] });
  await meta.chats(page, "messenger", false);
  assert.equal(calls[0].url.searchParams.get("fields"), "updated_time");
  meta.remembered.clear();
  answer(no, no, no, no, no, no, no, no);
  await assert.rejects(meta.chats(page, "messenger", false), { code: "again" });
  await assert.rejects(meta.chats(page, "messenger", false), { code: "again" });
  assert.equal(calls.length, 8);
  assert.match(calls[7].url.pathname, /^\/v27/);
  assert.match(calls[0].url.pathname, /^\/v23/);
  meta.remembered.clear();
});

test("a Page's own token links just that Page", async () => {
  const no = { error: { code: 100, message: "nonexisting field (accounts)" } };
  answer(no, no, { id: "1", name: "Bond", category: "Agency" });
  assert.deepEqual(await meta.pagesOf("PAGE"), [
    { page_id: "1", name: "Bond", instagram: null, token: "PAGE" },
  ]);
  answer(no, no, no);
  await assert.rejects(meta.pagesOf("PERSON"), { code: "other" });
  answer({ error: { code: 190, message: "expired" } });
  await assert.rejects(meta.pagesOf("OLD"), { code: "token" });
});

test("messages keep their files", async () => {
  answer({ data: [{ messages: { data: [
    { id: "m1", created_time: now, from: { id: "9" }, message: "", attachments: { data: [{ mime_type: "application/pdf", name: "a.pdf", file_url: "https://f" }] } },
  ] } }] });
  const [m] = await meta.messages(page, "messenger:9", 40);
  assert.deepEqual([m.kind, m.text, m.url, m.fromMe], ["document", "a.pdf", "https://f", false]);
  assert.equal(calls[0].url.searchParams.get("user_id"), "9");
});

test("sending, and what a refusal means", async () => {
  answer({ message_id: "1" });
  await meta.sendText(page, "messenger:9", "سلام");
  assert.deepEqual(JSON.parse(calls[0].init.body), {
    recipient: { id: "9" },
    messaging_type: "RESPONSE",
    message: { text: "سلام" },
  });
  const closed = { error: { code: 10, error_subcode: 2018278 } };
  answer(closed, { message_id: "2" });
  await meta.sendText(page, "messenger:9", "متأخر");
  assert.equal(JSON.parse(calls.at(-1).init.body).tag, "HUMAN_AGENT");
  const refusal = async (error: any) => {
    answer({ error }, { error: { code: 200, message: "human agent" } });
    return meta.sendText(page, "messenger:9", "x").then(() => "", (e) => e.code);
  };
  assert.equal(await refusal({ code: 10, error_subcode: 2018278 }), "window");
  assert.equal(await refusal({ code: 200, message: "pages_messaging" }), "permission");
  assert.equal(await refusal({ code: 190 }), "token");
  await assert.rejects(meta.sendText(page, "messenger:9/../x", "x"));
});

test("long messages are cut without losing a letter", () => {
  const text = "كلمة طويلة ".repeat(300).trim();
  for (const p of ["messenger", "instagram"] as const) {
    const parts = meta.split(text, p);
    assert.ok(parts.length > 1);
    assert.equal(parts.join(" "), text);
    for (const x of parts) {
      assert.ok(p === "messenger" ? x.length <= 2000 : new TextEncoder().encode(x).length <= 1000);
    }
  }
  assert.equal(meta.split("س".repeat(1200), "instagram").join(""), "س".repeat(1200));
});
