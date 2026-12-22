import 'dart:convert';

import 'text_utils.dart';

/// What the WhatsApp Web page currently shows.
class ChatState {
  const ChatState({
    this.linked,
    this.code,
    this.qr,
    this.title,
    this.phone,
    this.isGroup = false,
  });

  /// Null while the page is still loading.
  final bool? linked;

  /// The code to type in the phone's WhatsApp, while linking.
  final String? code;

  /// The QR code to link with, as an image data URL.
  final String? qr;
  final String? title;
  final String? phone;
  final bool isGroup;

  bool get inChat => title != null;

  factory ChatState.parse(String message) {
    final m = jsonDecode(message) as Map<String, dynamic>;
    final title = (m['title'] as String?)
        ?.replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '')
        .trim();
    final hasTitle = title != null && title.isNotEmpty;
    return ChatState(
      linked: m['linked'] as bool?,
      code: m['code'] as String?,
      qr: m['qr'] as String?,
      title: hasTitle ? title : null,
      // A title is only a number when nothing else is in it; "Shop 0101..."
      // is a name.
      phone: hasTitle && RegExp(r'^\+[\d\s()\-]+$').hasMatch(title)
          ? normalizePhone(title)
          : switch (m['phone']) {
              final String p => normalizePhone('+$p'),
              _ => null,
            },
      isGroup: m['group'] == true,
    );
  }
}

/// Runs inside WhatsApp Web. It fits the two-pane desktop page on a phone by
/// showing one pane at a time, and reports which chat is open. It reads the
/// chat's title and number only, never the messages, and sends nothing.
///
/// It relies on the page's ids and data-testid marks. When they are missing it
/// changes nothing, which leaves WhatsApp's own layout.
const whatsAppScript = r'''
(() => {
  if (window.__crm) return;
  const html = document.documentElement;
  const style = document.createElement('style');
  style.textContent = `
    html[data-crm] [data-crm-up] { min-width: 0 !important; }
    html[data-crm] [data-crm-part=root] { width: 100vw !important; max-width: none !important; }
    html[data-crm=list] [data-crm-part=list] { flex: 1 1 0 !important; min-width: 0 !important; max-width: none !important; }
    html[data-crm=list] [data-crm-part=chat] { display: none !important; }
    html[data-crm=chat] [data-crm-part=chat] { flex: 0 0 100% !important; width: 100% !important; min-width: 0 !important; max-width: none !important; }
    html[data-crm=chat] [data-crm-part=list] { position: absolute !important; width: 100% !important; max-width: none !important; height: 100% !important; opacity: 0 !important; z-index: -1 !important; visibility: hidden !important; pointer-events: none !important; }
    html[data-crm=chat] [data-crm-part=root] > header { display: none !important; }
  `;
  (document.head || html).appendChild(style);

  const mark = (el, name, value) => {
    if (el.getAttribute(name) !== value) el.setAttribute(name, value);
  };
  const childOf = (root, el) => {
    while (el && el.parentElement !== root) el = el.parentElement;
    return el;
  };
  // The closest element holding both panes.
  const rootOf = (side, other) => {
    let el = side.parentElement;
    while (el && !el.contains(other)) el = el.parentElement;
    return el;
  };

  let stay = false;   // the user went back but WhatsApp kept the chat open
  let sent = '';

  function layout(side, main) {
    const other = main || document.querySelector('[data-testid="intro-panel"]');
    const root = window.__crmFull ? null
      : other ? rootOf(side, other) : side.closest('.two, .three');
    if (!root || root === document.body || root === html) {
      html.removeAttribute('data-crm');
      return;
    }
    for (const el of document.querySelectorAll('[data-crm-part]')) {
      if (!root.contains(el)) el.removeAttribute('data-crm-part');
    }
    mark(root, 'data-crm-part', 'root');
    mark(childOf(root, side), 'data-crm-part', 'list');
    if (other) mark(childOf(root, other), 'data-crm-part', 'chat');
    for (let el = root; el && el !== html; el = el.parentElement) mark(el, 'data-crm-up', '');
    mark(html, 'data-crm', main && !stay ? 'chat' : 'list');
  }

  // The linking pages are made for a desktop: drop the minimum width, then
  // shrink whatever is still wider than the phone.
  let zoom = 1;
  function setZoom(value) {
    if (value === zoom) return;
    zoom = value;
    html.style.zoom = value === 1 ? '' : value;
  }
  function fitLogin() {
    // Off screen the page has no size to fit to; showing it is a resize.
    if (window.__crmFull || innerWidth < 100) return;
    mark(html, 'data-crm', 'login');
    let ratio = 1, relaxed = false;
    for (const el of [html, ...document.querySelectorAll('body, body *')]) {
      const css = getComputedStyle(el);
      if (parseFloat(css.minWidth) > innerWidth && !el.hasAttribute('data-crm-up')) {
        mark(el, 'data-crm-up', '');
        relaxed = true;
      }
      const scrolls = el === html || /auto|scroll/.test(css.overflowX);
      if (scrolls && el.clientWidth > innerWidth / 2 && el.scrollWidth > el.clientWidth + 1) {
        ratio = Math.min(ratio, el.clientWidth / el.scrollWidth);
      }
    }
    // The centred code row spills over both edges, which no scroller reports.
    const row = codeRow();
    if (row) {
      let spill = 0;
      for (const el of row.el.querySelectorAll('*')) {
        const box = el.getBoundingClientRect();
        if (box.width) spill = Math.max(spill, -box.left, box.right - innerWidth);
      }
      if (spill > 0) ratio = Math.min(ratio, innerWidth / (innerWidth + 2 * spill + 16));
    }
    if (relaxed) later(); // measure again without the minimum widths
    else if (ratio < 1) setZoom(Math.max(0.4, Math.floor(zoom * ratio * 100) / 100));
  }

  // The code is drawn one letter per box: XXXX-XXXX.
  function codeRow() {
    const marked = document.querySelector('[data-link-code]');
    const read = (text) => {
      const t = (text || '').replace(/[\s,\-\u2013\u200e\u200f]/g, '');
      return /^[A-Z0-9]{8}$/.test(t) ? t.slice(0, 4) + '-' + t.slice(4) : null;
    };
    if (marked) {
      const code = read(marked.getAttribute('data-link-code')) || read(marked.textContent);
      if (code) return { el: marked, code };
    }
    for (const el of document.querySelectorAll('body div')) {
      if (el.querySelectorAll('*').length >= 8 && el.textContent.length < 24) {
        const code = read(el.textContent);
        if (code) return { el, code };
      }
    }
    return null;
  }

  // The code is a drawing, so changes to it reach no observer: see the timer.
  function qrImage() {
    for (const c of document.querySelectorAll('canvas')) {
      if (c.width < 100 || c.width !== c.height) continue;
      try { return c.toDataURL('image/png'); } catch (_) {}
    }
    return null;
  }

  let linking = false;

  function report(side, main) {
    if (side) linking = false;
    else if (location.pathname.startsWith('/login') || document.querySelector('canvas, [data-link-code]')) linking = window.__crmLinking = true;
    const state = { linked: side ? true : linking ? false : null };
    if (linking) { const row = codeRow(); state.code = row ? row.code : null; state.qr = row ? null : qrImage(); }
    if (main && !stay) {
      const head = main.querySelector('header');
      const title = main.querySelector('[data-testid="conversation-info-header-chat-title"]')
        || (head && head.querySelector('span[dir="auto"]'));
      state.title = title ? title.textContent : null;
      const ids = [...main.querySelectorAll('[data-id]')].map((e) => e.getAttribute('data-id'));
      state.group = ids.some((id) => id.includes('@g.us'));
      if (!state.group) {
        const found = ids.map((id) => id.match(/(\d{8,15})@c\.us/)).find(Boolean);
        if (found) state.phone = found[1];
      }
    }
    const text = JSON.stringify(state);
    if (text !== sent) { sent = text; CRM.postMessage(text); }
  }

  function update() {
    const side = document.getElementById('side');
    const main = document.getElementById('main');
    if (!main) stay = false;
    if (side) { setZoom(1); layout(side, main); } else fitLogin();
    report(side, main);
  }

  let queued = false;
  const later = () => {
    if (queued) return;
    queued = true;
    setTimeout(() => { queued = false; update(); }, 60);
  };

  window.__crm = {
    update,
    // Closes the chat the way WhatsApp's own Escape key does, so new messages
    // are not marked as read behind the list.
    back() {
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true }));
      setTimeout(() => {
        if (document.getElementById('main')) stay = true;
        update();
      }, 250);
    },
  };
  document.addEventListener('click', (e) => {
    if (e.target.closest && e.target.closest('#side')) { stay = false; later(); }
  }, true);
  new MutationObserver(later).observe(html, { childList: true, subtree: true, characterData: true });
  addEventListener('resize', later);
  setInterval(() => { if (linking) later(); }, 1000);
  update();
})();
''';
