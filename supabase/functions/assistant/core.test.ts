import assert from "node:assert/strict";
import test from "node:test";
import * as ai from "./core.ts";

let calls: { url: string; body: any }[] = [];
function answer(data: any, status = 200) {
  calls = [];
  globalThis.fetch = (async (url: any, init: any) => {
    calls.push({ url: String(url), body: init.body && JSON.parse(init.body) });
    return new Response(JSON.stringify(data), { status });
  }) as any;
}
const says = (text: string) => ({ candidates: [{ content: { parts: [{ text }] } }] });
const b64 = (s: string) => Buffer.from(s, "latin1").toString("base64");
const chat = [{ fromMe: false, text: "بكام؟", at: "2026-12-23 10:00" }];

test("a reply uses the notes and says when they do not cover it", async () => {
  answer(says('{"reply":" الباقة بـ 5000 ","sure":true}'));
  assert.deepEqual(
    await ai.suggest("K", [{ title: "الأسعار", body: "الباقة 5000" }], "منى", chat),
    { reply: "الباقة بـ 5000", sure: true },
  );
  const sent = calls[0].body.contents[0].parts[0].text;
  assert.match(sent, /الباقة 5000[\s\S]*منى[\s\S]*CUSTOMER: بكام؟/);
  assert.ok(!calls[0].url.includes("K"), "the key is not in the address");
  answer(says("sorry"));
  await assert.rejects(ai.suggest("K", [], "منى", chat), { code: "empty" });
  await assert.rejects(
    ai.suggest("K", [{ title: "x", body: "x".repeat(500000) }], "منى", chat),
    { code: "big" },
  );
});

test("voice notes are told apart by their bytes", async () => {
  answer(says("عايز أحجز"));
  assert.equal(await ai.hear("K", b64("OggS and the rest")), "عايز أحجز");
  assert.equal(calls[0].body.contents[0].parts[0].inlineData.mimeType, "audio/ogg");
  assert.equal(ai.audioType(b64("\0\0\0\x20ftypM4A ")), "audio/m4a");
  assert.equal(ai.audioType(b64("\xff\xf1\x50\x80")), "audio/aac");
  assert.equal(ai.audioType(b64("\xff\xfb\x90\x00")), "audio/mp3");
  assert.throws(() => ai.audioType(b64("<html>")), { code: "file" });
});

test("files: text is taken as it is, unknown ones are refused", async () => {
  answer(says("السعر 100"));
  const bytes = new TextEncoder().encode(" عنوان ");
  assert.equal(await ai.read("K", "text/plain", bytes), "عنوان");
  assert.equal(calls.length, 0);
  assert.equal(await ai.read("K", "application/pdf", bytes), "السعر 100");
  await assert.rejects(ai.read("K", "application/zip", bytes), { code: "file" });
});

test("what a refusal means", async () => {
  const code = (data: any, status: number) => {
    answer(data, status);
    return ai.check("K").then(() => "", (e) => e.code);
  };
  const bad = { error: { message: "x", details: [{ reason: "API_KEY_INVALID" }] } };
  assert.equal(await code(bad, 400), "key");
  assert.equal(await code({}, 429), "busy");
  assert.equal(await code({}, 503), "again");
  assert.equal(await code({}, 400), "other");
});
