// Opens the pages a salesperson sent a customer, to know what they are about.
import { lookup } from "node:dns/promises";
import { isIP } from "node:net";

const MOST = 300000;

/** Addresses that are not out on the internet are never asked. */
export function outside(ip: string): boolean {
  const v = isIP(ip);
  if (v === 4) {
    const [a, b] = ip.split(".").map(Number);
    return !(a === 0 || a === 10 || a === 127 || a >= 224 ||
      (a === 100 && b >= 64 && b < 128) || (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b < 32) || (a === 192 && (b === 168 || b === 0)) ||
      (a === 198 && (b === 18 || b === 19)));
  }
  // Only the public range, without those that carry an IPv4 address inside.
  return v === 6 && /^[23]/.test(ip) && !/^(2002|2001:0{0,4}:|2001::)/i.test(ip);
}

async function allowed(url: URL): Promise<boolean> {
  if (url.protocol !== "https:" || url.port || url.username || url.password) return false;
  const host = url.hostname;
  if (!host.includes(".") || isIP(host.replace(/[[\]]/g, ""))) return false;
  if (/\.(local|internal|localhost)$/i.test(host)) return false;
  const found = await lookup(host, { all: true });
  return found.length > 0 && found.every((f) => outside(f.address));
}

const plain = (html: string) =>
  html.replace(/<(script|style|noscript|svg|head)\b[\s\S]*?<\/\1>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/g, " ").replace(/&quot;/g, '"').replace(/&#0?39;/g, "'")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&")
    .replace(/\s+/g, " ").trim();

/** Title, description and the first words of a page. */
export function about(html: string): string {
  const meta = (name: string) => {
    const tag = html.match(
      new RegExp(`<meta[^>]+(?:property|name)=["']${name}["'][^>]*>`, "i"),
    )?.[0];
    return tag?.match(/content=(?:"([^"]*)"|'([^']*)')/i)?.slice(1).find(Boolean) ?? "";
  };
  const title = meta("og:title") || (html.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] ?? "");
  const parts = [title, meta("og:description") || meta("description"), plain(html).slice(0, 1500)];
  return parts.map(plain).filter(Boolean).join(" | ").slice(0, 2000);
}

/** What the page says, or nothing when it does not open. */
export async function open(address: string): Promise<string> {
  try {
    let url = new URL(address);
    const signal = AbortSignal.timeout(6000);
    for (let hop = 0; hop < 4; hop++) {
      if (!await allowed(url)) return "";
      const r = await fetch(url, {
        redirect: "manual",
        signal,
        headers: { "User-Agent": "Mozilla/5.0 (compatible; LinkPreview)", Accept: "text/html" },
      });
      const to = r.headers.get("location");
      if (r.status >= 300 && r.status < 400 && to) {
        await r.body?.cancel();
        url = new URL(to, url);
        continue;
      }
      if (!r.ok || !/text\/html/.test(r.headers.get("content-type") ?? "")) {
        await r.body?.cancel();
        return "";
      }
      const reader = r.body!.getReader();
      const bytes: Uint8Array[] = [];
      for (let size = 0; size < MOST;) {
        const { done, value } = await reader.read();
        if (done) break;
        bytes.push(value);
        size += value.length;
      }
      await reader.cancel().catch(() => {});
      return about(await new Blob(bytes as BlobPart[]).text());
    }
  } catch (e) {
    console.warn(`link: ${e}`);
  }
  return "";
}

/** The newest links WE sent. A customer's are left alone: one may do something. */
export function sent(chat: { fromMe: boolean; text: string }[]): string[] {
  const all = chat.filter((l) => l.fromMe)
    .flatMap((l) => String(l.text).match(/https:\/\/[^\s<>"'،]+/g) ?? [])
    .map((l) => l.replace(/[.,;:!?)\]]+$/, ""))
    .filter((l) => !/^https:\/\/(wa\.me|(?:[\w-]+\.)?whatsapp\.com)\//.test(l));
  return [...new Set(all.reverse())].slice(0, 4);
}
