// Runs inside the linked WhatsApp Web page, on top of wa-js. Tells the app
// about one-to-one chats and new messages, and answers its requests. It sends
// a message only when the user pressed send in the app.
(() => {
  const DAYS = 365;
  const post = (m) => CRM.postMessage(JSON.stringify(m));
  const HIDDEN = new Set(['e2e_notification', 'notification', 'notification_template', 'gp2', 'protocol',
    'ciphertext', 'broadcast_notification', 'reaction', 'album', 'pinned_message']);
  const PLAIN = new Set(['chat', 'image', 'video', 'ptt', 'audio', 'document', 'sticker', 'location', 'vcard',
    'multi_vcard', 'call_log', 'revoked']);

  const attempt = (f) => { try { return f(); } catch (_) { return undefined; } };
  const idOf = (x) => (x && (x._serialized || x.$1 || (x.toString && x.toString()))) || null;

  const phones = new Map();   // chat id -> phone, for chats that hide it behind a "lid"
  const asked = new Set();
  function phoneOf(chat) {
    const wid = chat.id;
    if (wid.server === 'c.us') return wid.user;
    const key = idOf(wid);
    if (phones.has(key)) return phones.get(key);
    const pn = attempt(() => WPP.whatsapp.functions.getPhoneNumber(wid))
      || attempt(() => window.require('WAWebLidMigrationUtils').toPn(wid))
      || attempt(() => chat.contact.phoneNumber);
    if (pn && pn.user) { phones.set(key, pn.user); return pn.user; }
    if (!asked.has(key)) {
      asked.add(key);
      Promise.resolve(attempt(() => WPP.contact.getPnLidEntry(key))).then((entry) => {
        const p = entry && entry.phoneNumber;
        const user = p && (p.user || (p.id || p._serialized || '').split('@')[0]);
        if (user) { phones.set(key, user); later(); }
      }, () => {});
    }
    return null;
  }

  // The name people gave themselves often comes only with their messages.
  const names = new Map();
  function nameOf(chat) {
    const c = chat.contact || {};
    const key = idOf(chat.id);
    const list = attempt(() => chat.msgs.getModelsArray()) || [];
    const name = c.name || c.verifiedName || c.pushname || names.get(key)
      || attempt(() => list.map(nameIn).find(Boolean));
    if (name) return name;
    if (!names.has(key)) { names.set(key, null); lookInto(key); }
    return null;
  }
  // Loaded messages carry their id as text: true_<chat>_<key>.
  const fromMe = (m) => typeof m.id === 'string' ? m.id.startsWith('true_')
    : !!m.id && (typeof m.id.fromMe === 'boolean' ? m.id.fromMe : (idOf(m.id) || '').startsWith('true_'));
  const nameIn = (m) => {
    return !fromMe(m) && typeof m.notifyName === 'string' && m.notifyName.trim() || null;
  };
  // Some lookups never answer; one of them must not hold up the rest.
  const soon = (ask, ms = 5000) => Promise.race([
    Promise.resolve().then(ask).catch(() => null),
    new Promise((r) => setTimeout(() => r(null), ms)),
  ]);
  // Whether we ever answered: the list itself knows only the newest message.
  const answered = new Set();
  const checked = new Set();
  function repliedIn(chat) {
    const key = idOf(chat.id);
    const list = attempt(() => chat.msgs.getModelsArray()) || [];
    if (list.some((m) => fromMe(m) && message(m))) answered.add(key);
    else if (!checked.has(key)) { checked.add(key); lookInto(key); }
    return answered.has(key);
  }
  const waiting = new Set();
  let finding = false;
  function lookInto(key) { waiting.add(key); findNames(); }
  async function findNames() {
    if (finding) return;
    finding = true;
    while (waiting.size) {
      const [key] = waiting;
      waiting.delete(key);
      try {
        const chat = attempt(() => WPP.chat.get(key));
        if (chat) await load(chat, 15, true);
        const list = chat && attempt(() => chat.msgs.getModelsArray().concat(found.get(key) || []));
        if ((list || []).some((m) => fromMe(m) && message(m))) { answered.add(key); later(); }
        let name = (list || []).map(nameIn).find(Boolean);
        if (!name && names.has(key)) {
          const entry = await soon(() => WPP.contact.getPnLidEntry(key));
          const c = (entry && entry.contact) || {};
          name = c.name || c.verifiedName || c.pushname;
        }
        if (name) { names.set(key, name); later(); }
      } catch (_) {}
      await new Promise((r) => setTimeout(r, 100));
    }
    finding = false;
  }

  function message(m) {
    if (!m || !m.type || HIDDEN.has(m.type)) return null;
    // The body of a picture or video is its thumbnail, not text.
    const text = m.type === 'chat' ? m.body : m.caption || (m.type === 'document' ? m.filename : null);
    return {
      id: idOf(m.id),
      fromMe: fromMe(m),
      kind: PLAIN.has(m.type) ? m.type : 'other',
      text: typeof text === 'string' ? text.slice(0, 5000) : null,
      mime: m.type === 'document' && typeof m.mimetype === 'string' ? m.mimetype : null,
      t: m.t || 0,
      ack: typeof m.ack === 'number' ? m.ack : 0,
    };
  }

  const mine = () => {
    const ids = [attempt(() => WPP.conn.getMyUserId()), attempt(() => WPP.conn.getMyUserLid())];
    return new Set(ids.filter(Boolean).map((w) => w.user));
  };
  let me = new Set();

  function summary(chat) {
    const wid = chat.id;
    if (!wid || !(wid.server === 'c.us' || wid.server === 'lid')) return null;
    if (wid.user === '0' || me.has(wid.user)) return null;
    const t = chat.t || 0;
    if (t < Date.now() / 1000 - DAYS * 86400) return null;
    const list = attempt(() => chat.msgs.getModelsArray()) || [];
    let last = null;
    for (let i = list.length - 1; i >= 0 && !last; i--) last = message(list[i]);
    return {
      id: idOf(wid),
      phone: phoneOf(chat),
      name: nameOf(chat),
      t,
      unread: Math.max(0, chat.unreadCount || 0),
      replied: repliedIn(chat),
      last: last && { fromMe: last.fromMe, kind: last.kind, text: last.text && last.text.slice(0, 120) },
    };
  }

  // Sends only what changed since the last time.
  const known = new Map();
  function pushChats() {
    if (!me.size) me = mine();
    const changed = [];
    for (const chat of WPP.whatsapp.ChatStore.getModelsArray()) {
      const s = attempt(() => summary(chat));
      if (!s) continue;
      const text = JSON.stringify(s);
      if (known.get(s.id) === text) continue;
      known.set(s.id, text);
      changed.push(s);
    }
    if (changed.length) post({ type: 'chats', chats: changed });
  }
  let queued = false;
  function later() {
    if (queued) return;
    queued = true;
    setTimeout(() => {
      queued = false;
      try { pushChats(); } catch (e) { post({ type: 'error', message: String(e) }); }
    }, 400);
  }

  const chatIdOf = (m) => idOf(attempt(() => m.chat.id)) || idOf(m.id && m.id.remote);
  // A chat may be filed under the customer's hidden id instead of the number.
  const askedAs = new Map();
  async function find(id) {
    const direct = attempt(() => WPP.chat.get(id));
    if (direct) return direct;
    const entry = await soon(() => WPP.contact.getPnLidEntry(id));
    const other = entry && [entry.lid, entry.phoneNumber].map(idOf).find((x) => x && x !== id);
    const c = other && attempt(() => WPP.chat.get(other));
    if (c) askedAs.set(idOf(c.id), id);
    return c || null;
  }

  // The way WhatsApp's own page loads a chat when it is scrolled up. Newer
  // pages hand the messages back without adding them to the chat.
  async function earlier(c) {
    const f = attempt(() => window.require('WAWebChatLoadMessages').loadEarlierMsgs);
    if (!f) return [];
    for (const args of [[{ chat: c }], [{ chat: c, msgs: c.msgs }], [c, c.msgs]]) {
      try {
        const got = await soon(() => f(...args), 8000);
        if (got) return Array.isArray(got) ? got : got.messages || [];
      } catch (_) {}
    }
    return [];
  }

  // The newest messages the page can get at, oldest first.
  // Kept, as the page may hand each part of a chat over only once; and one
  // load at a time, so that two do not split the parts between them.
  const found = new Map();
  const loading = new Map();
  function load(c, count, deep) {
    const key = idOf(c.id);
    const next = (loading.get(key) || Promise.resolve()).then(() => loadNow(c, count, deep));
    loading.set(key, next.catch(() => {}));
    return next;
  }
  async function loadNow(c, count, deep) {
    const key = idOf(c.id);
    const all = new Map();
    const raw = new Map();
    const add = (list) => {
      const before = all.size;
      for (const m of Array.isArray(list) ? list : []) {
        const x = attempt(() => message(m));
        if (!x || !x.id) continue;
        raw.set(x.id, m);
        all.set(x.id, x);
      }
      return all.size > before;
    };
    const here = () => (attempt(() => c.msgs.getModelsArray()) || []);
    add(found.get(key));
    add(here());
    // Looking back starts at the last message WhatsApp marked. Without a mark
    // it finds nothing, so any message that is there has to do.
    const marked = attempt(() => idOf(c.lastReceivedKey));
    const anchor = marked || attempt(() => idOf(here().slice(-1)[0].id));
    if (anchor) {
      const [back, after] = await Promise.all([
        soon(() => WPP.chat.getMessages(key, { count, ...(marked ? {} : { id: anchor }) }), 10000),
        soon(() => WPP.chat.getMessages(key, { count: 100, id: anchor, direction: 'after' })),
      ]);
      add(back);
      add(after);
    }
    if (deep) {
      attempt(() => { if (c.msgs.msgLoadState) c.msgs.msgLoadState.noEarlierMsgs = false; });
      for (let i = 0; i < 12 && all.size < count; i++) {
        const got = await earlier(c);
        const more = add(got);
        if (!add(here()) && !more) break;
      }
    }
    found.set(key, [...raw.values()]);
    return [...all.values()].sort((a, b) => a.t - b.t);
  }

  // A linked device is given only part of each chat. The rest is on the phone,
  // which sends it when asked, as WhatsApp's own page does.
  const asking = new Map();   // chat id -> how many messages are wanted
  async function askPhone(c, chat, count, have) {
    const key = idOf(c.id);
    if (asking.has(key)) return;
    const end = attempt(() => c.endOfHistoryTransferType);
    const facts = `${have}/${count} e${end ?? '-'} k${attempt(() => c.lastReceivedKey) ? 1 : 0}`
      + ` l${attempt(() => window.require('WAWebChatLoadMessages').loadEarlierMsgs) ? 1 : 0}`;
    const tell = (on, note) => post({ type: 'history', chat, asking: on, note });
    if (end === 1) return tell(false, `${facts} all`);
    asking.set(key, count);
    tell(true, facts);
    let note = facts;
    try {
      await window.require('WAWebSendNonMessageDataRequest').sendPeerDataOperationRequest(3, { chatId: c.id });
      await new Promise((r) => setTimeout(r, 60000));
    } catch (e) { note = `${facts} ${String((e && e.message) || e).slice(0, 80)}`; }
    asking.delete(key);
    tell(false, note);
  }
  const uploads = new Map();
  const urls = new Map();
  async function mediaUrl(id) {
    if (!urls.has(id)) urls.set(id, URL.createObjectURL(await WPP.chat.downloadMedia(id)));
    return urls.get(id);
  }
  let player = null;

  const actions = {
    async open({ chat, count, quick }) {
      const c = await find(chat);
      if (!c) { post({ type: 'history', chat, asking: false, note: 'no chat' }); return []; }
      const key = idOf(c.id);
      let list;
      if (quick && !asking.has(key)) list = await load(c, count, false);
      else {
        // What the phone sends is older than what was asked for before.
        if (quick) count = asking.get(key) + 50;
        list = await load(c, count, true);
        if (!quick && list.length < count) askPhone(c, chat, count, list.length);
      }
      return list;
    },
    // The app is back in front; the connection may have died meanwhile.
    async wake() {
      window.dispatchEvent(new Event('online'));
      later();
    },
    async read({ chat }) {
      const c = await find(chat);
      if (c) await WPP.chat.markIsRead(idOf(c.id));
    },
    async send({ chat, text, confirmed }) {
      const sent = await WPP.chat.sendTextMessage(chat, text, {
        createChat: true, linkPreview: false, detectMentioned: false,
        // Otherwise the message shows up at once and its ticks follow.
        waitForAck: !!confirmed,
      });
      return { id: sent.id };
    },
    async part({ upload, data }) {
      if (!uploads.has(upload)) uploads.set(upload, []);
      uploads.get(upload).push(Uint8Array.from(atob(data), (c) => c.charCodeAt(0)));
    },
    async file({ chat, upload, name, mime, voice }) {
      const file = new File(uploads.get(upload) || [], name, { type: mime });
      uploads.delete(upload);
      const sent = await WPP.chat.sendFileMessage(chat, file, {
        ...(voice ? { type: 'audio', isPtt: true, waveform: true } : { type: 'auto-detect' }), filename: name, mimetype: mime, createChat: true, detectMentioned: false,
        waitForAck: false,
      });
      return { id: sent.id };
    },
    async media({ id }) {
      const blob = await (await fetch(await mediaUrl(id))).blob();
      return await new Promise((done, fail) => {
        const r = new FileReader();
        r.onload = () => done(String(r.result).split(',')[1]);
        r.onerror = fail;
        r.readAsDataURL(blob);
      });
    },
    async play({ id }) {
      if (player) player.pause();
      player = new Audio(await mediaUrl(id));
      player.onended = () => post({ type: 'played', id });
      await player.play();
    },
    async stop() { if (player) player.pause(); },
  };

  window.__bridge = {
    async call(request, action, args) {
      try {
        post({ type: 'reply', request, value: (await actions[action](args)) ?? null });
      } catch (e) {
        post({ type: 'reply', request, error: String((e && e.message) || e) });
      }
    },
  };

  let started = false;
  function start() {
    if (started) return;
    started = true;
    post({ type: 'ready' });
    pushChats();
    WPP.whatsapp.ChatStore.on('add remove change:t change:unreadCount change:name change:lastReceivedKey', later);
    WPP.on('chat.new_message', (m) => {
      const x = message(m);
      const id = chatIdOf(m);
      if (x) for (const chat of new Set([id, askedAs.get(id) || id])) post({ type: 'message', chat, message: x });
      later();
    });
    WPP.on('chat.msg_ack_change', (e) => {
      post({ type: 'ack', ack: e.ack, ids: (e.ids || []).map(idOf) });
    });
    WPP.on('conn.online', (online) => { post({ type: 'online', online: !!online }); later(); });
    // History keeps arriving for a while after linking.
    setInterval(later, 20000);
  }
  WPP.on('conn.main_ready', start);
  WPP.on('conn.logout', () => post({ type: 'logout' }));
  const wait = setInterval(() => {
    if (attempt(() => WPP.conn.isMainReady())) start();
    if (started) clearInterval(wait);
  }, 1500);
})();
