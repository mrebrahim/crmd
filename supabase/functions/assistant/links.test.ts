import assert from "node:assert/strict";
import test from "node:test";
import * as links from "./links.ts";

test("only public addresses are opened", async () => {
  for (const ip of ["127.0.0.1", "10.1.2.3", "169.254.169.254", "172.20.0.1", "192.168.1.1", "100.64.0.1", "0.0.0.0", "::1", "fd00::1", "fe80::1", "::ffff:10.0.0.1", "2002:0a00:1::", "x"]) {
    assert.equal(links.outside(ip), false, ip);
  }
  assert.ok(links.outside("8.8.8.8"));
  assert.ok(links.outside("2606:4700::1111"));
  let asked = 0;
  globalThis.fetch = (async () => (asked++, new Response(""))) as any;
  for (const url of ["http://example.com", "https://127.0.0.1/", "https://[::1]/", "https://kong/", "https://a.internal/", "https://u:p@example.com/", "https://example.com:8443/", "nonsense"]) {
    assert.equal(await links.open(url), "", url);
  }
  assert.equal(asked, 0);
});

test("a page is told by its title, description and text", () => {
  const html = `<html><head><title>x</title><meta property="og:title" content="كورس &amp; شهادة">
    <meta content='3 شهور' name='description'></head><body><script>bad()</script><p>السعر  5000</p></body>`;
  assert.equal(links.about(html), "كورس & شهادة | 3 شهور | السعر 5000");
});

test("only links we sent, newest first, once", () => {
  const line = (fromMe: boolean, text: string) => ({ fromMe, text });
  assert.deepEqual(
    links.sent([
      line(true, "بص https://a.com/x. وكمان https://b.com/y"),
      line(false, "https://evil.com/confirm"),
      line(true, "https://wa.me/20100 https://a.com/x"),
    ]),
    ["https://a.com/x", "https://b.com/y"],
  );
});
