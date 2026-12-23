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
  // Chats of customers being worked on. They go before all others, or they
  // would wait behind everybody who wrote since.
  let wanted = [];
  const warmed = new Map();
  async function warm({ chat, bare }) {
    const c = await find(chat);
    if (!c) return;
    const seen = listOf(await load(c, 40, 6000));
    if (seen.length) post({ type: 'messages', chat, messages: seen });
    if (seen.some((m) => m.fromMe)) { answered.add(idOf(c.id)); later(); }
    if (seen.length > 1 || !bare) return;
    await dig(c, chat, 40, true);
    // What the phone sends may take longer than this waited.
    const times = (warmed.get(chat) || 0) + 1;
    warmed.set(chat, times);
    if (collect(c).size < 2 && times < 3) wanted.push({ chat, bare });
  }
  function lookInto(key) { waiting.add(key); findNames(); }
  async function findNames() {
    if (finding) return;
    finding = true;
    while (waiting.size || wanted.length) {
      // One small look at a time, and only while nothing else goes on.
      while (preparing || sending || digging.size || Date.now() < quietUntil) await new Promise((r) => setTimeout(r, 1000));
      if (wanted.length) {
        const since = Date.now();
        try { await warm(wanted.shift()); } catch (_) {}
        await new Promise((r) => setTimeout(r, Date.now() - since > 4000 ? 4000 : 700));
        continue;
      }
      const [key] = waiting;
      waiting.delete(key);
      const from = Date.now();
      try {
        const chat = attempt(() => WPP.chat.get(key));
        const list = chat ? [...(await load(chat, 15, 4000)).values()] : [];
        // Kept on the phone, so that the chat opens at once when it is wanted.
        const seen = list.map((m) => attempt(() => message(m))).filter(Boolean);
        if (seen.length) post({ type: 'messages', chat: key, messages: seen });
        if (seen.some((m) => m.fromMe)) { answered.add(key); later(); }
        let name = list.map(nameIn).find(Boolean);
        if (!name && names.has(key)) {
          const entry = await soon(() => WPP.contact.getPnLidEntry(key));
          const c = (entry && entry.contact) || {};
          name = c.name || c.verifiedName || c.pushname;
        }
        if (name) { names.set(key, name); later(); }
      } catch (_) {}
      // A page that answers slowly has enough to do.
      await new Promise((r) => setTimeout(r, Date.now() - from > 2000 ? 20000 : 700));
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
      // What WhatsApp showed of a link's page.
      link: m.type === 'chat' && typeof m.title === 'string' && m.title
        ? [m.title, m.description].filter((x) => typeof x === 'string' && x).join(' - ').slice(0, 500) : undefined,
      mime: m.type === 'document' && typeof m.mimetype === 'string' ? m.mimetype : null,
      file: m.type === 'document' && typeof m.filename === 'string' ? m.filename.slice(0, 200) : undefined,
      size: (m.type === 'document' || m.type === 'video') && Number(m.size) > 0 ? Number(m.size) : undefined,
      seconds: m.type === 'video' && Number(m.duration) > 0 ? Number(m.duration) : undefined,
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
    }, 1000);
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
  let form = 0;
  async function earlier(c) {
    const f = attempt(() => window.require('WAWebChatLoadMessages').loadEarlierMsgs);
    if (!f) return [];
    const forms = [[{ chat: c }], [{ chat: c, msgs: c.msgs }], [c, c.msgs]];
    for (; form < forms.length; form++) {
      try {
        const got = await Promise.race([f(...forms[form]), new Promise((r) => setTimeout(r, 8000))]);
        return Array.isArray(got) ? got : (got && got.messages) || [];
      } catch (_) {} // Another version of the page: ask the other way.
    }
    return [];
  }

  // What was seen of each chat. Kept, as the page may hand each part of a chat
  // over only once.
  const found = new Map();
  function collect(c, ...lists) {
    const key = idOf(c.id);
    if (!found.has(key)) found.set(key, new Map());
    const raw = found.get(key);
    for (const list of [attempt(() => c.msgs.getModelsArray()), ...lists]) {
      for (const m of Array.isArray(list) ? list : []) {
        const x = attempt(() => message(m));
        if (x && x.id) raw.set(x.id, m);
      }
    }
    return raw;
  }
  const listOf = (raw) => [...raw.values()].map((m) => attempt(() => message(m))).filter(Boolean).sort((a, b) => a.t - b.t);

  // What the page has at hand, within [ms].
  async function load(c, count, ms) {
    const key = idOf(c.id);
    // Looking back starts at the last message WhatsApp marked. Without a mark
    // it finds nothing, so any message that is there has to do.
    const marked = attempt(() => idOf(c.lastReceivedKey));
    const anchor = marked || attempt(() => idOf(c.msgs.getModelsArray().slice(-1)[0].id));
    if (!anchor) return await fromStorage(c, count, ms);
    // An answer that takes longer is not waited for, but not lost either.
    const ask = (options) => soon(async () => {
      collect(c, await WPP.chat.getMessages(key, options));
      const show = shows.get(key);
      if (show) show();
    }, ms);
    const had = collect(c).size;
    await Promise.all([
      ask({ count, ...(marked ? {} : { id: anchor }) }),
      ask({ count: 100, id: anchor, direction: 'after' }),
    ]);
    // The mark may be on a message this device never got.
    const last = marked && attempt(() => idOf(c.msgs.getModelsArray().slice(-1)[0].id));
    if (last && last !== marked && collect(c).size === had) await ask({ count, id: last });
    return collect(c).size ? collect(c) : await fromStorage(c, count, ms);
  }

  // What the page has stored, by chat: only the ids, as the text is locked.
  // Looking through it takes a moment, so one look serves all for a while.
  let look = null;
  let lookedAt = 0;
  function stored() {
    if (look && Date.now() - lookedAt < 5000) return look;
    lookedAt = Date.now();
    look = new Promise((done, fail) => {
      const open = indexedDB.open('model-storage');
      open.onerror = () => fail(open.error);
      // Not there yet: it is the page's to make.
      open.onupgradeneeded = () => open.transaction.abort();
      open.onsuccess = () => {
        const db = open.result;
        const keys = db.transaction(['message'], 'readonly').objectStore('message').getAllKeys();
        keys.onerror = () => { db.close(); fail(keys.error); };
        keys.onsuccess = () => {
          db.close();
          const all = new Map();
          for (const k of keys.result) {
            const chat = typeof k === 'string' && k.split('_')[1];
            if (chat) all.has(chat) ? all.get(chat).push(k) : all.set(chat, [k]);
          }
          done(all);
        };
      };
    });
    look.catch(() => {});
    return look;
  }
  async function idsIn(c) {
    const key = idOf(c.id);
    const all = await soon(stored, 8000);
    if (!all) return [];
    if (all.has(key)) return all.get(key);
    // Stored before the chat moved to the customer's other id.
    const entry = await soon(() => WPP.contact.getPnLidEntry(key));
    return (entry && [entry.lid, entry.phoneNumber].map(idOf).map((x) => all.get(x)).find(Boolean)) || [];
  }
  const newestOf = (ids) => new Promise((done, fail) => {
    const open = indexedDB.open('model-storage');
    open.onerror = () => fail(open.error);
    open.onsuccess = () => {
      const db = open.result;
      const work = db.transaction(['message'], 'readonly');
      const rows = [];
      for (const id of ids.slice(-1000)) {
        const row = work.objectStore('message').get(id);
        row.onsuccess = () => { if (row.result && !HIDDEN.has(row.result.type)) rows.push({ id, t: row.result.t || 0 }); };
      }
      work.oncomplete = () => { db.close(); done(rows.sort((a, b) => b.t - a.t).map((r) => r.id)); };
      work.onerror = work.onabort = () => { db.close(); fail(work.error); };
    };
  });
  // A chat the page shows as empty may still have messages in its storage.
  async function fromStorage(c, count, ms) {
    const ids = await idsIn(c);
    const newest = ids.length ? await soon(() => newestOf(ids), ms) : null;
    if (newest && newest.length) {
      const key = idOf(c.id);
      const [one, before] = await Promise.all([
        soon(() => WPP.chat.getMessageById(newest[0]), ms),
        soon(() => WPP.chat.getMessages(key, { count, id: newest[0] }), ms),
      ]);
      collect(c, one ? [one] : [], before);
    }
    return collect(c);
  }

  // Asks the phone for what is further back. Its answer is thrown away by the
  // page for a chat whose first transfer never finished: such a chat misses
  // two marks, which are put where the page itself would have put them.
  let answer = '';
  let listening = false;
  async function askPhone(c) {
    // It is sending already.
    if (transferring()) return;
    const need = (name) => attempt(() => window.require(name));
    if (!listening) {
      listening = true;
      attempt(() => {
        const log = window.require('WAWebNonMessageDataRequestLoggingUtils');
        const was = log.logHistorySyncOnDemandResponse;
        if (typeof was !== 'function') return;
        log.logHistorySyncOnDemandResponse = function (...a) {
          answer = attempt(() => JSON.stringify(a).replace(/[^A-Z_]+/g, ' ').trim().slice(0, 30)) || 'yes';
          return was.apply(this, a);
        };
      });
    }
    attempt(() => {
      const prefs = need('WAWebUserPrefsHistorySync');
      const edge = prefs.getHistoryInitialSyncBoundary() || {};
      const jid = c.id.toJid ? c.id.toJid() : idOf(c.id);
      if (edge[jid] == null) prefs.setHistoryInitialSyncBoundary({ ...edge, [jid]: -1 });
    });
    if (attempt(() => c.endOfHistoryTransferType) == null) {
      await soon(() => need('WAWebHistorySyncWorkerCompatibleNotificationUtils').updateEndOfHistorySync(c.id,
        need('WAWebProtobufsHistorySync.pb').Conversation$EndOfHistoryTransferType.COMPLETE_BUT_MORE_MESSAGES_REMAIN_ON_PRIMARY));
    }
    phoneAsked.set(idOf(c.id), Date.now());
    return await step('phone', attempt(() => window.require('WAWebSendNonMessageDataRequest')
      .sendPeerDataOperationRequest(3, { chatId: c.id })), 20000);
  }

  // Gets every chat once, right after linking, while the app shows how far it
  // is. [gentle] once the user went on to work in the app.
  // The first transfer, in which the phone hands over its messages.
  const transfer = () => attempt(() => WPP.whatsapp.functions.getHistorySyncProgress()) || {};
  const transferring = () => transfer().inProgress === true;
  const transferNote = () => {
    const t = transfer();
    return `h${t.realProgress == null ? '-' : t.realProgress}${t.inProgress ? 'i' : ''}${t.incomplete ? 'x' : ''}`;
  };

  let preparing = false;
  let gentle = false;
  let progress = null;
  async function prepareAll(first, have) {
    preparing = true;
    const got = new Set(have);
    const empty = new Set();
    // Behind other apps a page's timers are slowed down to one a second or
    // worse, so a mere breath does without one.
    const pause = (ms) => new Promise((r) => {
      if (ms > 50 || typeof MessageChannel === 'undefined') { setTimeout(r, ms); return; }
      const c = new MessageChannel();
      c.port1.onmessage = () => { c.port1.close(); r(); };
      c.port2.postMessage(0);
    });
    const free = async () => { while (sending || (gentle && Date.now() < quietUntil)) await pause(500); };
    const all = () => {
      const chats = WPP.whatsapp.ChatStore.getModelsArray().filter((c) => attempt(() => summary(c)))
        .sort((a, b) => (b.t || 0) - (a.t || 0)).map((c) => idOf(c.id));
      const newest = chats.filter((id) => !first.includes(id));
      return [...new Set([...first.slice(0, 40), ...newest.slice(0, 30), ...first, ...newest])];
    };
    // Nobody waits for more than the followed customers and the newest chats,
    // which are the first ones of all.
    let front = null;
    const enough = () => {
      if (!front || !front.every((id) => got.has(id) || empty.has(id))) return;
      front = null;
      post({ type: 'enough' });
    };
    const tell = (stage) => {
      const chats = front || all();
      const done = chats.filter((id) => got.has(id) || (stage === 'read' && empty.has(id))).length;
      progress = { type: 'prepare', stage, total: chats.length, done, percent: transfer().realProgress || 0 };
      post(progress);
    };
    const one = async (id) => {
      const c = attempt(() => WPP.chat.get(id)) || await find(id);
      const seen = c ? listOf(await load(c, 40, 5000)) : [];
      if (c) waiting.delete(idOf(c.id));
      if (seen.length) {
        post({ type: 'messages', chat: id, messages: seen });
        if (seen.some((m) => m.fromMe)) { answered.add(idOf(c.id)); later(); }
        got.add(id);
        empty.delete(id);
      } else empty.add(id);
    };
    const read = async (until = Infinity) => {
      const left = all().filter((id) => !got.has(id) && !empty.has(id));
      const worker = async (n) => {
        while (left.length && !(gentle && n) && Date.now() < until) {
          await free();
          const id = left.shift();
          if (!id) return;
          const from = Date.now();
          try { await one(id); } catch (_) { empty.add(id); }
          tell('read');
          enough();
          // A page that answers slowly has enough to do.
          const slow = Date.now() - from > 3000;
          if (slow && n) return;
          await pause(slow ? 1500 : gentle ? 700 : 20);
        }
      };
      await Promise.all([0, 1, 2].map(worker));
    };
    let told = false;
    const open = async (partial) => {
      const here = await soon(stored, 8000);
      const chats = all();
      const missing = chats.filter((id) => !got.has(id)).length;
      told = true;
      progress = null;
      post({
        type: 'prepared', missing, total: chats.length, partial,
        note: `${chats.length - missing}/${chats.length} d${here ? here.size : '-'} ${transferNote()}`,
      });
      // The rest comes while the user works.
      gentle = true;
    };
    try {
      // The page is left alone while the phone hands over its messages:
      // reading in the middle of it can cut it short.
      let last = '';
      let moved = Date.now();
      while (transferring() && Date.now() - moved < 90000) {
        const now = `${transferNote()} ${all().length}`;
        if (now !== last) { last = now; moved = Date.now(); }
        tell('transfer');
        await pause(1000);
      }
      const until = Date.now() + 180000;
      front = all().slice(0, Math.min(first.length, 40) + 30);
      tell('read');
      enough();
      await read(until);
      const partial = Date.now() >= until;
      await open(partial);
      if (partial) await read();
      // The phone is asked for the ones that matter most, not for hundreds.
      const asks = [...empty].slice(0, 60);
      const tried = new Map();
      let gain = Date.now();
      let count = got.size;
      while (empty.size && Date.now() - gain < 60000) {
        await free();
        const c = asks.length ? await find(asks.shift()) : null;
        if (c && !transferring()) askPhone(c).catch(() => {});
        await pause(5000);
        await read();
        const here = await soon(stored, 8000);
        for (const id of here ? [...empty] : []) {
          // Only those that got something since the last look.
          const n = (here.get(id) || []).length;
          if (n === (tried.get(id) || 0)) continue;
          tried.set(id, n);
          await free();
          await one(id).catch(() => {});
        }
        if (got.size > count || asks.length) { count = got.size; gain = Date.now(); }
      }
    } catch (e) { post({ type: 'error', message: String(e) }); }
    if (!told) await open(true);
    preparing = false;
    findNames();
  }
  const shows = new Map();

  // The chat as WhatsApp's own page opens it, for when asking gave nothing.
  async function openInPage(c, show) {
    const key = idOf(c.id);
    await soon(() => WPP.chat.openChatBottom(key), 8000);
    for (let i = 0; i < 8 && !collect(c).size; i++) await new Promise((r) => setTimeout(r, 1000));
    show();
    await soon(() => WPP.chat.closeChat(), 2000);
  }

  // A customer may have an older chat under the other one of their two ids.
  async function fromTwin(c, count) {
    const key = idOf(c.id);
    const entry = await soon(() => WPP.contact.getPnLidEntry(key));
    const id = entry && [entry.lid, entry.phoneNumber].map(idOf).find((x) => x && x !== key);
    const other = id && attempt(() => WPP.chat.get(id));
    if (other && other !== c) collect(c, [...(await load(other, count, 8000)).values()]);
  }

  // Goes on after the chat is open: first what is further back in the page,
  // then what only the phone has. A linked device is given part of each chat;
  // the phone sends the rest when asked, as WhatsApp's own page does.
  const digging = new Map();
  const phoneAsked = new Map();
  const eager = new Set(); // Somebody is looking at these.
  async function dig(c, chat, count, quiet) {
    const key = idOf(c.id);
    const tell = (on, note) => {
      if (on) digging.set(key, note);
      post({ type: 'history', chat, asking: on, note });
    };
    if (!quiet) eager.add(key);
    // Opened again meanwhile: the work goes on, and the app has to know.
    if (digging.has(key)) return tell(true, digging.get(key));
    let size = collect(c).size;
    const show = () => {
      const raw = collect(c);
      if (raw.size > size) post({ type: 'messages', chat, messages: listOf(raw) });
      const more = raw.size > size;
      size = raw.size;
      return more;
    };
    shows.set(key, show);
    const back = async () => {
      attempt(() => { if (c.msgs.msgLoadState) c.msgs.msgLoadState.noEarlierMsgs = false; });
      for (let i = 0; i < 6 && size < count; i++) {
        const had = size;
        collect(c, await earlier(c));
        show();
        if (size === had) break;
      }
    };
    // The page itself marks a chat as read when it opens it, so only for one
    // that is on the user's screen.
    let opened = false;
    const open = async () => {
      if (size || opened || !eager.has(key)) return;
      opened = true;
      await openInPage(c, show);
      if (size) await back();
    };
    let note = '';
    try {
      tell(true, 'loading');
      if (!size) { await Promise.all([load(c, count, 6000), fromTwin(c, count)]); show(); }
      await back();
      const end = attempt(() => c.endOfHistoryTransferType);
      note = `${size}/${count} e${end ?? '-'} k${attempt(() => c.lastReceivedKey) ? 1 : 0}`
        + ` f${form} d${(await idsIn(c)).length} m${attempt(() => c.msgs.getModelsArray().length) ?? '-'} ${attempt(() => document.visibilityState[0]) || ''}`;
      if (size < count && end !== 1) {
        tell(true, note);
        // The app asks again by itself; the phone is not to be bothered as often.
        const fresh = Date.now() - (phoneAsked.get(key) || 0) > 300000;
        let refused = null;
        const phone = () => {
          refused = null;
          answer = '';
          askPhone(c).catch((e) => { refused = e; });
        };
        // The phone takes its time, so it is asked before anything else slow.
        if (fresh) phone();
        await open();
        const had = size;
        let again = opened && size > 0;
        for (let i = 0; i < (fresh ? (quiet ? 5 : 16) : 2) && size === had; i++) {
          await new Promise((r) => setTimeout(r, 2500));
          if (refused) {
            // It needs a message to start from, and there may be one by now.
            if (!again) break;
            again = false;
            phone();
          }
          await load(c, count, 4000);
          show();
          await back();
          await open();
        }
        if (answer) note += ` ${answer}`;
        if (refused) throw refused;
      } else {
        await open();
      }
    } catch (e) { note += ` ${String((e && e.message) || e).slice(0, 80)}`; }
    digging.delete(key);
    eager.delete(key);
    tell(false, size < count ? note : null);
  }
  const uploads = new Map();
  // The library looks a message up by the chat named in its id, which may be
  // the customer's other id by now, or not have the message at hand yet.
  async function ownId(id) {
    const [me, chat, ...rest] = id.split('_');
    const here = (x) => attempt(() => WPP.whatsapp.MsgStore.get(x));
    if (here(id)) return id;
    const entry = await soon(() => WPP.contact.getPnLidEntry(chat));
    const other = entry && [entry.lid, entry.phoneNumber].map(idOf).find((x) => x && x !== chat);
    const ids = other ? [id, [me, other, ...rest].join('_')] : [id];
    for (const x of ids) {
      if (here(x) || await soon(() => WPP.chat.getMessageById(x), 6000)) return x;
    }
    return id;
  }
  async function blobOf(id) {
    const own = await ownId(id);
    try { return await step('media', WPP.chat.downloadMedia(own), 60000); } catch (_) {
      // Often it is only a hiccup, or the phone was asked for it meanwhile.
      await new Promise((r) => setTimeout(r, 2000));
      return await step('media', WPP.chat.downloadMedia(own), 180000);
    }
  }
  const held = new Map();
  const inText = (blob) => new Promise((done, fail) => {
    const r = new FileReader();
    r.onload = () => done(String(r.result).split(',')[1] || '');
    r.onerror = () => fail(new Error('media: unreadable'));
    r.readAsDataURL(blob);
  });

  // What the user does comes before what is only being looked up.
  let sending = 0;
  let quietUntil = 0;
  async function first(work) {
    sending++;
    try { return await work(); } finally { sending--; quietUntil = Date.now() + 3000; }
  }
  // Says which part of the work never came back.
  const step = (name, work, ms) => Promise.race([
    Promise.resolve(work).catch((e) => { throw new Error(`${name}: ${(e && e.message) || e}`); }),
    new Promise((_, no) => setTimeout(() => no(new Error(`${name}: timeout`)), ms)),
  ]);

  const actions = {
    // Answers at once with what is at hand. More follows by itself.
    async open({ chat, count, quick }) {
      if (quick && sending) return [];
      // The quick look comes every few seconds while a chat is on screen.
      if (!quick) quietUntil = Date.now() + 5000;
      let c = await find(chat);
      // Right after the start the list is not complete yet.
      for (let i = 0; i < 5 && !c && !quick; i++) {
        await new Promise((r) => setTimeout(r, 1000));
        c = attempt(() => WPP.chat.get(chat));
      }
      if (!c) { post({ type: 'history', chat, asking: false, note: 'no chat' }); return []; }
      if (quick) return listOf(collect(c)).slice(-count);
      const raw = await load(c, count, 3000);
      if (raw.size < count) dig(c, chat, count);
      else post({ type: 'history', chat, asking: false, note: null });
      return listOf(raw);
    },
    async ping() { return true; },
    async relink() { WPP.conn.logout().catch(() => {}); },
    async prepare({ first, have, gentle: slowly }) {
      gentle = !!slowly;
      if (!preparing) prepareAll(first, have);
      else if (progress) post(progress);
    },
    async prefer({ chats }) {
      wanted = [...chats, ...wanted];
      findNames();
    },
    // The app is back in front; the connection may have died meanwhile.
    async wake() {
      if (offline) window.dispatchEvent(new Event('online'));
      later();
    },
    async read({ chat }) {
      const c = await find(chat);
      if (c) await WPP.chat.markIsRead(idOf(c.id));
    },
    async send({ chat, text, confirmed }) {
      return await first(async () => {
        const c = await find(chat);
        const put = attempt(() => WPP.whatsapp.functions.addAndSendMsgToChat);
        if (!c || !put) {
          const sent = await step('send', WPP.chat.sendTextMessage(chat, text, {
            createChat: true, linkPreview: false, detectMentioned: false, markIsRead: false, waitForAck: !!confirmed,
          }), 40000);
          return { id: sent.id };
        }
        // Straight into the chat that is there, without looking it up again.
        const raw = await step('prepare', WPP.chat.prepareRawMessage(c,
          { body: text, type: 'chat', subtype: null, urlText: null, urlNumber: null },
          { detectMentioned: false, linkPreview: false }), 15000);
        const [added, result] = await step('add', put(c, raw), 15000);
        Promise.resolve(result).catch(() => post({ type: 'ack', ack: -1, ids: [idOf(raw.id)] }));
        // From here on it is WhatsApp's: it shows a clock and keeps trying.
        await soon(() => added, 5000);
        if (confirmed) await result;
        return { id: idOf(raw.id) };
      });
    },
    async part({ upload, data }) {
      if (!uploads.has(upload)) uploads.set(upload, []);
      uploads.get(upload).push(Uint8Array.from(atob(data), (c) => c.charCodeAt(0)));
    },
    async file({ chat, upload, name, mime, voice }) {
      const file = new File(uploads.get(upload) || [], name, { type: mime });
      uploads.delete(upload);
      const c = await find(chat);
      const sent = await first(() => WPP.chat.sendFileMessage(c ? idOf(c.id) : chat, file, {
        markIsRead: false,
        ...(voice ? { type: 'audio', isPtt: true, waveform: true } : { type: 'auto-detect' }), filename: name, mimetype: mime, createChat: true, detectMentioned: false,
        waitForAck: false,
      }));
      return { id: sent.id };
    },
    // What a customer says of themselves. Nothing of it reaches them.
    async profile({ chat }) {
      const c = await find(chat);
      const contact = (c && c.contact) || {};
      const phone = c && attempt(() => phoneOf(c));
      const ids = [...new Set([phone && `${phone}@c.us`, c && idOf(c.id), chat].filter(Boolean))];
      let heard = false;
      const ask = async (get) => {
        for (const id of ids) {
          const got = await Promise.race([
            Promise.resolve().then(() => get(id)).then((v) => { heard = true; return v; }).catch(() => null),
            new Promise((r) => setTimeout(() => r(null), 6000)),
          ]);
          if (got) return got;
        }
        return null;
      };
      const about = await ask((id) => WPP.contact.getStatus(id));
      const plain = (v) => typeof v === 'string' ? v
        : v && typeof v === 'object' ? String(v.localized_display_name || v.localizedDisplayName || v.name || v.url || '') : '';
      const own = attempt(() => contact.isBusiness);
      const b = own === false ? null : await ask((id) => WPP.contact.getBusinessProfile(id));
      const business = b && [
        contact.verifiedName, ...[].concat(attempt(() => b.categories) || []),
        attempt(() => b.description), attempt(() => b.address), ...[].concat(attempt(() => b.website) || []),
      ].map(plain).map((x) => x.trim()).filter(Boolean).join(' · ');
      if (!heard) throw new Error('profile: no answer');
      return {
        name: contact.pushname || contact.verifiedName || null,
        about: plain(about && about.status !== undefined ? about.status : about).slice(0, 500) || null,
        business: (business || '').slice(0, 800) || null,
      };
    },
    async media({ id }) {
      return await inText(await blobOf(id));
    },
    // A video is too much for one answer: it is fetched, then handed over in
    // pieces. Only the last one is held.
    async fetch({ id }) {
      const blob = await blobOf(id);
      held.set(id, blob);
      return { size: blob.size, mime: blob.type };
    },
    async piece({ id, from, to }) {
      if (!held.has(id)) throw new Error('media: gone');
      return await inText(held.get(id).slice(from, to));
    },
    async drop({ id }) { held.delete(id); },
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

  let offline = false;
  let started = false;
  function start() {
    if (started) return;
    started = true;
    quietUntil = Date.now() + 10000;
    post({ type: 'ready' });
    // The chats are there before the connection is.
    connected();
    // The newest chats are the ones most likely to be opened.
    const newest = WPP.whatsapp.ChatStore.getModelsArray()
      .filter((c) => c.id && (c.id.server === 'c.us' || c.id.server === 'lid') && c.t)
      .sort((a, b) => b.t - a.t).slice(0, 80);
    for (const c of newest) lookInto(idOf(c.id));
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
    WPP.on('conn.online', (online) => { offline = !online; post({ type: 'online', online: !!online }); later(); });
    // History keeps arriving for a while after linking.
    setInterval(later, 20000);
  }
  let told = null;
  function connected() {
    const on = !!attempt(() => WPP.conn.isMainReady());
    if (started && on !== told) { told = on; post({ type: 'online', online: on }); later(); }
    return on;
  }
  WPP.on('conn.main_ready', () => { start(); setTimeout(connected, 0); });
  WPP.on('conn.logout', () => post({ type: 'logout' }));
  const wait = setInterval(() => {
    // What the page kept from last time can be read while it still connects.
    const kept = attempt(() => WPP.isReady && WPP.whatsapp.ChatStore.getModelsArray().length);
    if (kept || attempt(() => WPP.conn.isMainReady())) start();
    if (connected() && started) clearInterval(wait);
  }, 500);
})();
