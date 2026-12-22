import 'dart:convert';

import 'text_utils.dart';

/// What the WhatsApp Web page currently shows.
class ChatState {
  const ChatState({this.linked, this.title, this.phone, this.isGroup = false});

  /// Null while the page is still loading.
  final bool? linked;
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
    html[data-crm=chat] [data-crm-part=list] { position: absolute !important; width: 100% !important; max-width: none !important; height: 100% !important; visibility: hidden !important; pointer-events: none !important; }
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

  // The linking page keeps a desktop minimum width; let it shrink.
  function fitLogin() {
    if (window.__crmFull) return;
    for (const el of document.querySelectorAll('body *')) {
      if (parseFloat(getComputedStyle(el).minWidth) > innerWidth) mark(el, 'data-crm-up', '');
    }
    mark(html, 'data-crm', 'login');
  }

  function report(side, main) {
    const state = { linked: side ? true : location.pathname.startsWith('/login') || document.querySelector('canvas') ? false : null };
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
    if (side) layout(side, main); else fitLogin();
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
  update();
})();
''';
