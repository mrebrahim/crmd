// Talks to Meta's Graph API for the user's own Pages. No storage in here, so
// it runs in tests with a made-up Meta: node --test supabase/functions/meta/

const GRAPH = "https://graph.facebook.com";
const DAYS = 90;

export type Platform = "messenger" | "instagram";
export type Page = {
  page_id: string;
  name: string;
  instagram: string | null;
  token: string;
};
type Json = Record<string, any>;

/** `code` is what the app explains to the user; `message` is Meta's own. */
export class MetaError extends Error {
  code: string;
  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

function codeOf(e: Json): string {
  if (e.code === 190) return "token";
  if (e.code === 1 || e.code === 2) return "again";
  if ([4, 17, 32, 613, 80006].includes(e.code)) return "busy";
  if ([2018278, 2534022].includes(e.error_subcode)) return "window";
  if (e.code === 551 || e.error_subcode === 1545041) return "unreachable";
  if (e.code === 10 && /outside.*window/i.test(e.message ?? "")) return "window";
  if (e.code === 10 || (e.code >= 200 && e.code < 300)) return "permission";
  return "other";
}

export async function graph(
  token: string,
  path: string,
  params: Record<string, string> = {},
  body?: Json,
  version = "v23.0",
): Promise<Json> {
  const url = `${GRAPH}/${version}/${path}?${new URLSearchParams(params)}`;
  const response = await fetch(url, {
    method: body ? "POST" : "GET",
    // In a header, so the token never lands in a logged address.
    headers: {
      Authorization: `Bearer ${token}`,
      ...(body && { "Content-Type": "application/json" }),
    },
    body: body && JSON.stringify(body),
    signal: AbortSignal.timeout(40000),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || data.error) {
    const e = data.error ?? {};
    const code = codeOf(e);
    if (["again", "other", "permission"].includes(code)) {
      // The token is not in the path, and names are not in the error.
      console.warn(JSON.stringify({
        path: path.split("/").pop(),
        status: response.status,
        code: e.code,
        subcode: e.error_subcode,
        type: e.type,
        trace: e.fbtrace_id,
      }));
    }
    throw new MetaError(code, e.message ?? `HTTP ${response.status}`);
  }
  return data;
}

/** The Pages behind a token: a user's reaches several, a Page's only itself. */
export async function pagesOf(token: string): Promise<Page[]> {
  let accounts: Json;
  try {
    accounts = await graph(token, "me/accounts", {
      fields: "id,name,access_token,instagram_business_account{username}",
      limit: "100",
    });
  } catch (e) {
    if (!(e instanceof MetaError) || ["token", "busy"].includes(e.code)) throw e;
    const page = await pageItself(token);
    if (!page) throw e;
    return [page];
  }
  return (accounts.data ?? [])
    .filter((p: Json) => p.access_token)
    .map((p: Json) => toPage(p, p.access_token));
}

const toPage = (p: Json, token: string): Page => ({
  page_id: p.id,
  name: p.name,
  instagram: p.instagram_business_account?.username ?? null,
  token,
});

async function pageItself(token: string): Promise<Page | null> {
  // Only Pages have a category, so a person's token fails here. Without the
  // Instagram permissions the first question fails too.
  for (const more of [",instagram_business_account{username}", ""]) {
    try {
      const page = await graph(token, "me", {
        fields: `id,name,category${more}`,
      });
      return toPage(page, token);
    } catch (e) {
      if (!(e instanceof MetaError)) throw e;
    }
  }
  return null;
}

const seconds = (t: string) => Math.floor(Date.parse(t) / 1000);

function kindOf(m: Json): string {
  const a = m.attachments?.data?.[0];
  if (!a) return m.sticker ? "sticker" : m.message ? "chat" : "other";
  const mime = a.mime_type ?? "";
  if (a.image_data || mime.startsWith("image/")) return "image";
  if (a.video_data || mime.startsWith("video/")) return "video";
  if (mime.startsWith("audio/")) return "audio";
  return "document";
}

const isPage = (page: Page, who?: Json) =>
  !!who &&
  (who.id === page.page_id ||
    (!!page.instagram && who.username === page.instagram));

/** What worked last for a Page, or until when to leave it alone. */
export const remembered = new Map<
  string,
  { way: number; message: string; until?: number }
>();

/** The newest chats, or with `deep` everything from the last months. */
export async function chats(page: Page, platform: Platform, deep: boolean) {
  const messenger = platform === "messenger";
  const oldest = Date.now() / 1000 - DAYS * 86400;
  const list: Json[] = [];
  let after = "";
  const basic = `updated_time,participants${messenger ? ",unread_count" : ""}`;
  // The first look also has to tell whether the Page ever answered.
  const full = basic + `,messages.limit(${deep ? 5 : 1})` +
    "{message,from,sticker,attachments{mime_type}}";
  const plain = "updated_time,participants";
  // Some Pages get "unexpected error" for a question others answer, so there
  // are several ways to ask, the most telling first.
  const ways: Record<string, string>[] = [
    { platform, limit: messenger ? "50" : "20", fields: full },
    { platform, limit: "10", fields: full },
    { platform, limit: "25", fields: basic },
    { platform, limit: "5", fields: plain },
    { platform, limit: "25", fields: "updated_time" },
    ...(messenger
      ? [
        { folder: "inbox", limit: "25", fields: plain },
        { limit: "25", fields: plain },
      ]
      : []),
    { platform, limit: "10", fields: plain, version: "v27.0" },
  ];
  const key = `${page.page_id} ${platform}`;
  const past = remembered.get(key);
  if (past?.until && past.until > Date.now()) {
    throw new MetaError("again", past.message);
  }
  let way = past?.way ?? 0;
  const ask = async () => {
    while (true) {
      try {
        const { version, ...params } = ways[way];
        const answer = await graph(
          page.token,
          `${page.page_id}/conversations`,
          { ...params, ...(after && { after }) },
          undefined,
          version,
        );
        remembered.set(key, { way, message: "" });
        return answer;
      } catch (e) {
        if (!(e instanceof MetaError) || e.code !== "again") throw e;
        console.warn(`${key} way ${way}: ${e.message}`);
        if (++way < ways.length) continue;
        // Meta counts requests: leave a Page that refuses everything alone.
        const until = Date.now() + 5 * 60000;
        remembered.set(key, { way: 0, message: e.message, until });
        throw e;
      }
    }
  };
  let seen = 0, old = 0;
  const end = Date.now() + 45000;
  for (let i = 0; i < (deep ? 40 : 1) && Date.now() < end; i++) {
    const { data = [], paging } = await ask();
    if (data.length && !data[0].participants) {
      const details = await graph(page.token, "", {
        ids: data.map((c: Json) => c.id).join(","),
        fields: plain,
      });
      for (const c of data) Object.assign(c, details[c.id]);
    }
    seen += data.length;
    for (const c of data) {
      const person = c.participants?.data?.find((p: Json) => !isPage(page, p));
      const t = seconds(c.updated_time);
      if (t < oldest) old++;
      if (!person || t < oldest) continue;
      const last = c.messages?.data?.[0];
      list.push({
        id: `${platform}:${person.id}`,
        name: person.name ?? person.username ?? null,
        username: person.username ?? null,
        t,
        unread: c.unread_count ?? 0,
        replied: !!c.messages?.data?.some((m: Json) => isPage(page, m.from)),
        last: last && {
          fromMe: isPage(page, last.from),
          kind: kindOf(last),
          text: last.message?.slice(0, 120) || null,
        },
      });
    }
    after = paging?.next ? paging.cursors?.after ?? "" : "";
    if (!after || seconds(data.at(-1).updated_time) < oldest) break;
  }
  if (deep) {
    console.log(`${key}: ${seen} chats, ${old} too old, ${list.length} kept`);
  }
  return list;
}

/** `chat` is "messenger:<person>" or "instagram:<person>". */
function parse(chat: string): [Platform, string] {
  const m = /^(messenger|instagram):(\d+)$/.exec(chat ?? "");
  if (!m) throw new MetaError("other", "bad chat");
  return [m[1] as Platform, m[2]];
}

export async function messages(page: Page, chat: string, count: number) {
  const [platform, person] = parse(chat);
  // Instagram only tells what is in the newest 20.
  const limit = platform === "instagram" ? 20 : Math.min(count, 200);
  const { data } = await graph(page.token, `${page.page_id}/conversations`, {
    platform,
    user_id: person,
    fields: `messages.limit(${limit}){id,created_time,from,message,sticker,` +
      "attachments{mime_type,name,file_url,image_data,video_data}}",
  });
  return (data?.[0]?.messages?.data ?? []).map((m: Json) => {
    const a = m.attachments?.data?.[0];
    return {
      id: m.id,
      fromMe: isPage(page, m.from),
      kind: kindOf(m),
      text: m.message || a?.name || null,
      t: seconds(m.created_time),
      ack: 1,
      url: a?.image_data?.url ?? a?.video_data?.url ?? a?.file_url ??
        m.sticker ?? null,
    };
  });
}

/** Cuts at line or word ends; Instagram counts bytes, Messenger letters. */
export function split(text: string, platform: Platform): string[] {
  const size = (s: string) =>
    platform === "instagram" ? new TextEncoder().encode(s).length : s.length;
  const max = platform === "instagram" ? 1000 : 2000;
  const parts: string[] = [];
  let part = "";
  for (let piece of text.split(/(?<=\n)|(?<= )/)) {
    if (part && size(part + piece) > max) {
      parts.push(part);
      part = "";
    }
    while (size(piece) > max) {
      let cut = "";
      for (const letter of piece) {
        if (size(cut + letter) > max) break;
        cut += letter;
      }
      parts.push(cut);
      piece = piece.slice(cut.length);
    }
    part += piece;
  }
  if (part) parts.push(part);
  return parts.map((p) => p.trim()).filter(Boolean);
}

async function deliver(page: Page, person: string, message: Json) {
  const send = (how: Json) =>
    graph(page.token, `${page.page_id}/messages`, {}, {
      recipient: { id: person },
      ...how,
      message,
    });
  try {
    await send({ messaging_type: "RESPONSE" });
  } catch (e) {
    if (!(e instanceof MetaError) || e.code !== "window") throw e;
    // A person answering by hand gets 7 days instead of 24 hours, once Meta
    // has approved the app's "Human Agent" feature. Until then, and later
    // than that, the first refusal is what the user should see.
    try {
      await send({ messaging_type: "MESSAGE_TAG", tag: "HUMAN_AGENT" });
    } catch (late) {
      console.warn(`human agent: ${(late as Error).message}`);
      throw e;
    }
  }
}

export async function sendText(page: Page, chat: string, text: string) {
  const [platform, person] = parse(chat);
  for (const part of split(text, platform)) {
    await deliver(page, person, { text: part });
  }
}

export async function sendFile(
  page: Page,
  chat: string,
  url: string,
  mime: string,
) {
  const [, person] = parse(chat);
  const family = mime.split("/")[0];
  const type = ["image", "video", "audio"].includes(family) ? family : "file";
  await deliver(page, person, {
    attachment: { type, payload: { url, is_reusable: false } },
  });
}

export async function markSeen(page: Page, chat: string) {
  const [, person] = parse(chat);
  await graph(page.token, `${page.page_id}/messages`, {}, {
    recipient: { id: person },
    sender_action: "mark_seen",
  });
}
