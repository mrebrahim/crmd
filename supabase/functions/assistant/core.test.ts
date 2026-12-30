import assert from "node:assert/strict";
import test from "node:test";
import * as ai from "./core.ts";

let calls: { url: string; body: any }[] = [];
function answer(data: any, status = 200) {
  calls = [];
  globalThis.fetch = (async (url: any, init: any) => {
    calls.push({ url: String(url), body: typeof init.body === "string" ? JSON.parse(init.body) : init.body });
    return new Response(JSON.stringify(data), { status });
  }) as any;
}
const says = (text: string) => ({ candidates: [{ content: { parts: [{ text }] } }] });
const b64 = (s: string) => Buffer.from(s, "latin1").toString("base64");
const about = { business: "النور", sector: "عقارات" };
const chat = [{ fromMe: false, text: "بكام؟", at: "2026-12-23 10:00" }];

test("a reply uses the notes and says when they do not cover it", async () => {
  answer(says('{"reply":" الباقة بـ 5000 ","sure":true}'));
  assert.deepEqual(
    await ai.suggest(new ai.Key("K"), about, [{ title: "الأسعار", body: "الباقة 5000" }], [], "منى", chat),
    { reply: "الباقة بـ 5000", sure: true },
  );
  const sent = calls[0].body.contents[0].parts[0].text;
  assert.match(sent, /النور \(عقارات\)[\s\S]*الباقة 5000[\s\S]*منى[\s\S]*CUSTOMER: بكام؟/);
  assert.ok(!calls[0].url.includes("K"), "the key is not in the address");
  answer(says("sorry"));
  await assert.rejects(ai.suggest(new ai.Key("K"), about, [], [], "منى", chat), { code: "empty" });
  await assert.rejects(
    ai.suggest(new ai.Key("K"), about, [{ title: "x", body: "x".repeat(500000) }], [], "منى", chat),
    { code: "big" },
  );
});

test("it is held tighter when nobody reads the reply first", async () => {
  const system = () => JSON.stringify(calls[calls.length - 1].body);
  answer(says('{"reply":"x","sure":true}'));
  await ai.suggest(new ai.Key("K"), about, [], [], "منى", chat);
  assert.ok(!system().includes("nobody reads the reply"));
  answer(says('{"reply":"x","sure":true}'));
  await ai.suggest(new ai.Key("K"), about, [], [], "منى", chat, true);
  assert.ok(system().includes("nobody reads the reply"));
});

test("voice notes are told apart by their bytes", async () => {
  answer(says("عايز أحجز"));
  assert.equal(await ai.hear(new ai.Key("K"), b64("OggS and the rest")), "عايز أحجز");
  assert.equal(calls[0].body.contents[0].parts[0].inlineData.mimeType, "audio/ogg");
  assert.equal(ai.audioType(b64("\0\0\0\x20ftypM4A ")), "audio/m4a");
  assert.equal(ai.audioType(b64("\xff\xf1\x50\x80")), "audio/aac");
  assert.equal(ai.audioType(b64("\xff\xfb\x90\x00")), "audio/mp3");
  assert.throws(() => ai.audioType(b64("<html>")), { code: "file" });
});

test("files: text is taken as it is, unknown ones are refused", async () => {
  answer(says("السعر 100"));
  const bytes = new TextEncoder().encode(" عنوان ");
  assert.equal(await ai.read(new ai.Key("K"), "text/plain", bytes), "عنوان");
  assert.equal(calls.length, 0);
  assert.equal(await ai.read(new ai.Key("K"), "application/pdf", bytes), "السعر 100");
  await assert.rejects(ai.read(new ai.Key("K"), "application/zip", bytes), { code: "file" });
});

test("what a refusal means", async () => {
  const code = (data: any, status: number) => {
    answer(data, status);
    return ai.check(new ai.Key("K")).then(() => "", (e) => e.code);
  };
  const bad = { error: { message: "x", details: [{ reason: "API_KEY_INVALID" }] } };
  assert.equal(await code(bad, 400), "key");
  assert.equal(await code({}, 429), "busy");
  assert.equal(await code({}, 503), "again");
  assert.equal(await code({}, 400), "other");
});

const gpt = (text: string) => ({
  status: "completed",
  output: [
    { type: "reasoning", summary: [] },
    { type: "message", content: [{ type: "output_text", text }] },
  ],
});

test("a ChatGPT key goes to OpenAI, with the approved answers", async () => {
  answer(gpt('{"reply":"تمام","sure":true}'));
  const asked = [{ question: "بكام؟", answer: "بـ 5000 يا فندم" }];
  assert.deepEqual(await ai.suggest(new ai.Key("sk-1"), about, [], asked, "منى", chat), {
    reply: "تمام",
    sure: true,
  });
  const { url, body } = calls[0];
  assert.equal(url, "https://api.openai.com/v1/responses");
  assert.equal(body.store, false);
  assert.match(body.input[0].content[0].text, /Q: بكام؟\nA: بـ 5000 يا فندم/);
  const schema = body.text.format.schema;
  assert.equal(schema.type, "object");
  assert.equal(schema.additionalProperties, false);
  assert.equal(schema.properties.sure.type, "boolean");
});

test("ChatGPT hears voice notes and reads files", async () => {
  answer({ text: " عايز أحجز " });
  assert.equal(await ai.hear(new ai.Key("sk-1"), b64("OggS and the rest")), "عايز أحجز");
  assert.equal(calls[0].url, "https://api.openai.com/v1/audio/transcriptions");
  assert.equal(calls[0].body.get("file").name, "voice.ogg");
  answer(gpt("السعر 100"));
  const bytes = new Uint8Array([1]);
  await ai.read(new ai.Key("sk-1"), "application/pdf", bytes);
  assert.equal(calls[0].body.input[0].content[0].type, "input_file");
  await ai.read(new ai.Key("sk-1"), "image/png", bytes);
  assert.equal(calls[1].body.input[0].content[0].type, "input_image");
  answer({ error: { code: "insufficient_quota" } }, 429);
  await assert.rejects(ai.check(new ai.Key("sk-1")), { code: "money" });
});

test("gathered questions are new ones, once each", async () => {
  const q = (question: string, answer = "") => ({ question, answer });
  answer(gpt(JSON.stringify({ questions: [q("فين مكانكم؟ ", "الدقي"), q("فين مكانكم؟"), q("بكام؟"), q("")] })));
  assert.deepEqual(await ai.collect(new ai.Key("sk-1"), [chat], ["بكام؟"]), [
    q("فين مكانكم؟", "الدقي"),
  ]);
  answer(says("no"));
  await assert.rejects(ai.imagine(new ai.Key("K"), null, [], [], []), { code: "empty" });
});

test("people in a picture come back clean, doubts included", async () => {
  answer(says('{"leads":[{"name":" منى ","phone":"0100 123 4567","sure":true},{"phone":"0111","sure":"no"}]}'));
  const found = await ai.leads(new ai.Key("K"), "image/jpeg", "AAAA");
  assert.deepEqual(found[0], {
    name: "منى", phone: "0100 123 4567", company: "", job: "", city: "", about: "", sure: true,
  });
  assert.equal(found[1].name, "");
  assert.equal(found[1].sure, false);
  assert.equal(calls[0].body.contents[0].parts[0].inlineData.mimeType, "image/jpeg");
  await assert.rejects(ai.leads(new ai.Key("K"), "application/zip", "AAAA"), { code: "file" });
  answer(says("sorry"));
  await assert.rejects(ai.leads(new ai.Key("K"), "image/jpeg", "AAAA"), { code: "again" });
});

test("a picture or PDF in the chat is described, other files are not", async () => {
  answer(says("صورة إيصال تحويل بـ 500 جنيه"));
  assert.equal(await ai.look(new ai.Key("K"), "image/jpeg", "AAAA"), "صورة إيصال تحويل بـ 500 جنيه");
  assert.equal(calls[0].body.contents[0].parts[0].inlineData.data, "AAAA");
  await assert.rejects(ai.look(new ai.Key("K"), "application/zip", "AAAA"), { code: "file" });
  answer(says(""));
  await assert.rejects(ai.look(new ai.Key("K"), "application/pdf", "AAAA"), { code: "file" });
});

test("what a request counts for", async () => {
  const key = new ai.Key("K");
  assert.equal(key.units, 0);
  answer({ ...says("ok"), usageMetadata: { promptTokenCount: 3000, candidatesTokenCount: 100, thoughtsTokenCount: 200 } });
  await ai.read(key, "application/pdf", new Uint8Array([1]));
  assert.deepEqual([key.units, key.tokens], [1, 3300]);
  const big = new ai.Key("sk-1");
  answer({ ...gpt("ok"), usage: { input_tokens: 100000, output_tokens: 1000 } });
  await ai.read(big, "application/pdf", new Uint8Array([1]));
  assert.equal(big.units, 11);
  const failed = new ai.Key("K");
  answer({}, 503);
  await assert.rejects(ai.read(failed, "application/pdf", new Uint8Array([1])));
  assert.equal(failed.units, 0);
});

test("the coach reviews a chat and answers about it", async () => {
  const full = {
    answer: "", stage: " مهتمة ", block: "السعر", better: ["", "رد أسرع"], next: "اسألها", check: "",
    messages: [{ label: "سؤال", text: " أهم حاجة عندك إيه؟ " }, { label: "x", text: "" }],
  };
  const it = {
    customer: "منى", status: "Lead", comments: ["عايزة خصم"], now: "2026-12-23 12:00", chat,
    links: [{ url: "https://a.com", text: "كورس" }, { url: "https://b.com", text: "" }],
    ask: "", before: [],
  };
  answer(gpt(JSON.stringify(full)));
  const got = await ai.coach(new ai.Key("sk-1"), about, [], [], it);
  assert.deepEqual([got.stage, got.better, got.messages], [
    "مهتمة", ["رد أسرع"], [{ label: "سؤال", text: "أهم حاجة عندك إيه؟" }],
  ]);
  const text = calls[0].body.input[0].content[0].text;
  assert.match(text, /rated: Lead[\s\S]*عايزة خصم[\s\S]*CUSTOMER: بكام؟[\s\S]*a\.com: كورس[\s\S]*b\.com: \(did not open\)[\s\S]*<ask><\/ask>/);
  assert.equal(calls[0].body.text.format.schema.properties.messages.items.additionalProperties, false);

  answer(says(JSON.stringify({ answer: "قولها كده", messages: [] })));
  const more = await ai.coach(new ai.Key("K"), about, [], [], { ...it, ask: "غالي؟", before: [{ ask: "", answer: "مهتمة" }] });
  assert.equal(more.answer, "قولها كده");
  assert.match(calls[0].body.contents[0].parts[0].text, /YOU: مهتمة[\s\S]*<ask>غالي؟<\/ask>/);
  answer(says("{}"));
  await assert.rejects(ai.coach(new ai.Key("K"), about, [], [], it), { code: "empty" });
});

test("finding customers: each once, and only those asked about", async () => {
  answer(says(JSON.stringify({ found: [
    { n: 1, sure: true, why: " كاتب دكتور " }, { n: 1, sure: false, why: "x" },
    { n: 9, sure: true, why: "x" }, { n: 2, why: "" },
  ] })));
  const people = [{ n: 1, text: "الاسم: د. منى" }, { n: 2, text: "الاسم: علي" }];
  assert.deepEqual(await ai.find(new ai.Key("K"), "عايز دكاترة", people), [
    { n: 1, sure: true, why: "كاتب دكتور" }, { n: 2, sure: false, why: "" },
  ]);
  const sent = calls[0].body.contents[0].parts[0].text;
  assert.match(sent, /عايز دكاترة[\s\S]*n="1"[\s\S]*د. منى/);
  answer(says("sorry"));
  await assert.rejects(ai.find(new ai.Key("K"), "x", people), { code: "again" });
});

test("sorting customers: one group each, none that is empty", async () => {
  const p = (n: number) => ({ n, sure: true, why: "x" });
  answer(says(JSON.stringify({ groups: [
    { name: " دكاترة ", people: [p(1), p(1)] }, { name: "مدرسين", people: [p(1), p(2)] },
    { name: "عقارات", people: [p(9)] }, { name: "", people: [p(3)] },
  ] })));
  const people = [1, 2, 3].map((n) => ({ n, text: "الاسم: س" }));
  assert.deepEqual(await ai.sort(new ai.Key("K"), about, ["دكاترة"], people), [
    { name: "دكاترة", people: [p(1)] }, { name: "مدرسين", people: [p(2)] },
  ]);
  assert.match(calls[0].body.contents[0].parts[0].text, /عقارات[\s\S]*<have>\nدكاترة/);
  answer(says("sorry"));
  await assert.rejects(ai.sort(new ai.Key("K"), null, [], people), { code: "again" });
});
