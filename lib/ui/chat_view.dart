import 'dart:async';
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../assistant.dart';
import '../models.dart';
import '../chat_media.dart';
import '../chats.dart';
import '../desk.dart';
import '../meta_hub.dart';
import '../platform/device.dart';
import '../recorder.dart';
import '../store.dart';
import '../text_utils.dart';
import '../wa_hub.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'coach_sheet.dart';
import 'common.dart';
import 'quote_pages.dart';
import 'templates.dart';
import 'video_page.dart';
import 'old_chat.dart';

/// The customer's chat, drawn by the app, whichever app it comes from.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.contact});
  final Contact contact;

  /// Tests put their own here.
  static Recorder Function() recorder = Recorder.new;
  static ChatMedia files = ChatMedia();

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();
  late final Crm _crm = Scope.read(context);
  late final Desk _desk = Scope.deskOf(context);
  late final WhatsAppHub _hub = Scope.hubOf(context);
  late final MetaHub _meta = Scope.metaOf(context);
  late final Listenable _hubs = Listenable.merge([_hub, _meta]);
  late final Timer _poll;
  late final AppLifecycleListener _back;
  bool _asking = false;

  /// The one the user picked when there are several.
  ActivityType? _picked;
  int _count = 40;
  DateTime? _readUpTo;
  String? _opened;
  bool _loading = false;
  bool _failed = false;
  bool _sending = false;
  bool _thinking = false;

  late final _recorder = ChatView.recorder();
  bool _recorded = false;

  /// Runs while the user is talking.
  Timer? _clock;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    // Now, as a text may still be leaving when this is gone.
    _crm;
    if (onDesktop) _text.text = _desk.drafts.remove(widget.contact.id) ?? '';
    _hubs.addListener(_refresh);
    // Meta does not call by itself, and WhatsApp's page may miss one.
    _poll = Timer.periodic(const Duration(seconds: 4), (t) => _ask(t.tick));
    // Messages may have come while the app was away.
    _back = AppLifecycleListener(onResume: _load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _poll.cancel();
    _back.dispose();
    _clock?.cancel();
    if (_recorded) _recorder.dispose().ignore();
    for (final o in _outgoing) {
      o.gone?.cancel();
    }
    _hubs.removeListener(_refresh);
    if (onDesktop && _text.text.trim().isNotEmpty) {
      _desk.drafts[widget.contact.id] = _text.text;
    }
    _text.dispose();
    super.dispose();
  }

  List<ChatLink> get _links => chatsWith(_hub, _meta, widget.contact);

  ChatLink? get _link {
    final links = _links;
    return links
            .where((l) => l.session.typeOf(l.chatId) == _picked)
            .firstOrNull ??
        links.firstOrNull;
  }

  Future<void> _ask(int tick) async {
    final link = _link;
    // A chat that did not come is asked for again, without a button.
    if (_failed && link?.session is WaSession) return _load();
    if (link == null || _loading || _asking || _opened != link.chatId) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    _asking = true;
    try {
      switch (link.session) {
        case final MetaSession s when tick % 3 == 0:
          await s.refresh(link.chatId);
        case final WaSession s when s.status == LinkStatus.ready:
          // An empty chat is not taken for an answer.
          final empty = s.messages(link.chatId)?.isEmpty ?? true;
          if (empty && tick % 5 == 0 && !s.asking.contains(link.chatId)) {
            await s.open(link.chatId, count: _count);
          } else {
            await s.refresh(link.chatId);
          }
      }
    } catch (e) {
      debugPrint('$e');
    }
    _asking = false;
  }

  /// Opens the chat as soon as its session is ready.
  void _refresh() {
    if (!mounted) return;
    setState(() {});
    final link = _link;
    if (link == null || link.session.status != LinkStatus.ready) {
      _opened = null;
      _failed = false;
      if (link?.session case final WaSession s) {
        s.restore(link!.chatId).ignore();
      }
    } else if (!_loading && !_failed && _opened != link.chatId) {
      _load();
    } else if (link.chat case final chat?
        when _opened == link.chatId &&
            chat.unread > 0 &&
            chat.time != _readUpTo &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.paused) {
      _readUpTo = chat.time;
      link.session.markRead(link.chatId).ignore();
    }
  }

  Future<void> _load() async {
    final link = _link;
    if (link == null || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      await link.session.open(link.chatId, count: _count);
      _opened = link.chatId;
    } catch (e) {
      debugPrint('$e');
      // While it starts over, it is asked again as soon as it is ready.
      _failed = link.session.status == LinkStatus.ready;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (!_failed) _refresh();
  }

  /// Written here and not yet in the chat, oldest first.
  final _outgoing = <_Outgoing>[];

  /// Texts leave one after the other, in the order they were written.
  Future<void> _queue = Future.value();

  /// Shows the text in the chat right away; the sending goes on behind it.
  void _sendText() {
    final text = _text.text.trim();
    final link = _link;
    if (text.isEmpty || link == null) return;
    final out = _Outgoing(link.chatId, text, {
      for (final m in link.session.messages(link.chatId) ?? <Message>[]) m.id,
    });
    _text.clear();
    setState(() => _outgoing.add(out));
    _queue = _queue.then((_) async {
      final ok = await _deliver(link, (s, id) => s.send(id, text), text);
      if (!mounted) {
        // Another customer is open by now; it waits in this one's box.
        if (!ok && onDesktop) {
          _desk.drafts.update(
            widget.contact.id,
            (typed) => '$text\n$typed',
            ifAbsent: () => text,
          );
        }
        return;
      }
      if (ok) {
        // Its message is there by now, or about to be.
        out.gone = Timer(const Duration(seconds: 10), () => _forget(out));
      } else {
        _forget(out);
        // Nothing typed since is lost either.
        _text.text = [text, _text.text].where((x) => x.isNotEmpty).join('\n');
      }
    });
  }

  void _forget(_Outgoing out) {
    if (mounted) setState(() => _outgoing.remove(out));
  }

  /// The chat with what is on its way at the end of it.
  List<Message> _withOutgoing(String chatId, List<Message> messages) => [
    ...messages,
    for (final o in _outgoing)
      if (o.chatId == chatId &&
          !messages.any(
            (m) => m.fromMe && m.text == o.text && !o.before.contains(m.id),
          ))
        o.message,
  ];

  Future<void> _record() async {
    final session = _link?.session;
    if (session == null) return;
    _recorded = true;
    try {
      if (!await _recorder.start(opus: session is WaSession)) {
        if (mounted) {
          toast(
            context,
            tr(
              'اسمح للتطبيق يستخدم المايك من إعدادات $deviceName',
              'Allow the app to use the microphone in your $deviceName settings',
            ),
          );
        }
        return;
      }
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          tr('مقدرتش أشغل المايك', "Couldn't start the microphone"),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _seconds = 0;
      _clock = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() => _seconds++),
      );
    });
  }

  void _stopClock() => setState(() {
    _clock?.cancel();
    _clock = null;
  });

  Future<void> _dropVoice() async {
    _stopClock();
    try {
      await _recorder.cancel();
    } catch (e) {
      debugPrint('$e');
    }
  }

  Future<void> _sendVoice() async {
    _stopClock();
    final Recording? voice;
    try {
      voice = await _recorder.stop();
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          tr(
            'التسجيل متحفظش. جرب تاني',
            "The recording wasn't saved. Try again",
          ),
        );
      }
      return;
    }
    if (voice == null || !mounted) return;
    final (:name, :mime, :bytes, voice: note) = voice;
    await _send(
      (s, chatId) =>
          s.sendFile(chatId, name: name, mime: mime, bytes: bytes, voice: note),
    );
  }

  Future<void> _sendQuote() async {
    final file = await pickQuote(context, widget.contact);
    if (file == null || !mounted) return;
    await _send(
      (s, chatId) => s.sendFile(
        chatId,
        name: file.name,
        mime: file.mime,
        bytes: file.bytes,
      ),
    );
  }

  /// Puts the assistant's draft in the box; sending it stays with the user.
  Future<void> _suggest() async {
    final link = _link;
    final messages = link?.session.messages(link.chatId);
    if (link == null || messages == null || messages.isEmpty || _thinking) {
      return;
    }
    if (!aiIncluded(context)) return;
    setState(() => _thinking = true);
    try {
      final s = await Scope.read(context).assistant
          .suggest(widget.contact.name, link.session, messages);
      // Meanwhile the user may have typed, or moved to another chat.
      if (!mounted || _text.text.isNotEmpty || _link?.chatId != link.chatId) {
        return;
      }
      _text.text = s.reply;
      if (!s.sure) {
        toast(
          context,
          tr(
            'مش لاقي الإجابة في معلوماتك. راجع الرد قبل ما تبعته',
            "The answer isn't in your information. Check the reply before "
                "you send it",
          ),
        );
      }
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    } finally {
      if (mounted) setState(() => _thinking = false);
    }
  }

  final _talks = <String, CoachTalk>{};

  /// Has the coach look over the chat. What the user picks goes into the box.
  Future<void> _coach() async {
    final link = _link;
    if (link == null || !aiIncluded(context)) return;
    final text = await showSheet<String>(
      context,
      CoachSheet(
        contact: widget.contact,
        session: link.session,
        chatId: link.chatId,
        talk: _talks.putIfAbsent(link.chatId, CoachTalk.new),
      ),
    );
    if (text == null || !mounted || _link?.chatId != link.chatId) return;
    // Nothing typed before is lost.
    _text.text = [_text.text, text].where((x) => x.isNotEmpty).join('\n');
  }

  Future<void> _sendFiles() async {
    try {
      final files = await pickAttachments(context);
      await _offer(files);
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(context, tr('مقدرتش أفتح الملف', "Couldn't open the file"));
      }
    }
  }

  Future<void> _dropped(List<DropItem> items) async {
    try {
      final files = await readAttachments(context, [
        for (final f in items)
          if (f is! DropItemDirectory)
            (name: f.name, size: f.length, read: f.readAsBytes),
      ]);
      await _offer(files);
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(context, tr('مقدرتش أفتح الملف', "Couldn't open the file"));
      }
    }
  }

  /// A picture or files that were copied elsewhere. Text goes into the box by
  /// itself.
  Future<void> _paste() async {
    try {
      final copied = [
        for (final p in await Pasteboard.files()) DropItemFile(p),
      ];
      if (!mounted) return;
      if (copied.isNotEmpty) {
        return await _offer(
          await readAttachments(context, [
            for (final f in copied)
              (name: f.name, size: f.length, read: f.readAsBytes),
          ]),
        );
      }
      if (await Clipboard.hasStrings()) return;
      final picture = await Pasteboard.image;
      if (picture == null || picture.isEmpty) return;
      await _offer([
        (
          name: tr('صورة.png', 'Picture.png'),
          mime: 'image/png',
          bytes: picture,
        ),
      ]);
    } catch (e) {
      debugPrint('Paste: $e');
    }
  }

  /// Nothing leaves before the user sees to whom, and what.
  Future<void> _offer(List<Attachment> files) async {
    final session = _link?.session;
    if (files.isEmpty || !mounted || session == null) return;
    final names = files.map((f) => f.name).join('\n');
    if (!await confirm(
      context,
      tr(
        'تبعت لـ ${widget.contact.shownName}؟\n$names',
        'Send to ${widget.contact.shownName}?\n$names',
      ),
      tr('ابعت', 'Send'),
    )) {
      return;
    }
    if (!mounted) return;
    await _send((s, chatId) async {
      for (final f in files) {
        await s.sendFile(chatId, name: f.name, mime: f.mime, bytes: f.bytes);
      }
    });
  }

  Future<void> _sendTemplate() async {
    final choice = await showSheet<TemplateChoice>(
      context,
      const TemplateSheet(),
    );
    if (choice == null || !mounted) return;
    final t = choice.template;
    if (choice.edit) {
      _text.text = t.body!;
      return;
    }
    final crm = Scope.read(context);
    await _send((s, chatId) async {
      // Everything is at hand before the first message leaves.
      final files = [for (final f in t.files) (f, await crm.templateFile(f))];
      if (t.body case final body?) await s.send(chatId, body);
      for (final (f, bytes) in files) {
        await s.sendFile(chatId, name: f.name, mime: f.mime, bytes: bytes);
      }
    }, t.body);
  }

  Future<bool> _send(
    Future<void> Function(ChatSession session, String chatId) action, [
    String? text,
  ]) async {
    final link = _link;
    if (link == null || _sending) return false;
    setState(() => _sending = true);
    final ok = await _deliver(link, action, text);
    if (mounted) setState(() => _sending = false);
    return ok;
  }

  /// Where WhatsApp gets linked again, or another try at opening it.
  void _connect(ChatSession session) {
    if (session.status == LinkStatus.failed) {
      session.retry().ignore();
      return;
    }
    final hub = Scope.hubOf(context);
    Navigator.of(context).popUntil((r) => r.isFirst);
    hub.askLink();
  }

  /// A button that does nothing says why instead.
  VoidCallback? _able(ChatSession session, VoidCallback action) => _sending
      ? null
      : switch (session.status) {
          LinkStatus.needsLink || LinkStatus.failed => () => toast(
            context,
            session.status == LinkStatus.failed
                ? session.error ??
                      tr(
                        'مفيش اتصال. دوس "جرب تاني"',
                        'No connection. Press "Try again"',
                      )
                : tr(
                    'الواتساب مش مربوط. دوس "اربط" الأول',
                    'WhatsApp isn\'t linked. Press "Link" first',
                  ),
          ),
          _ => action,
        };

  /// What is sent while WhatsApp opens leaves as soon as it is there.
  static Future<void> _whenOpen(ChatSession s) async {
    for (
      var i = 0;
      i < 240 &&
          (s.status == LinkStatus.starting || s.status == LinkStatus.syncing);
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<bool> _deliver(
    ChatLink link,
    Future<void> Function(ChatSession session, String chatId) action,
    String? text,
  ) async {
    final crm = _crm;
    final contact = widget.contact;
    var ok = false;
    try {
      await _whenOpen(link.session);
      await action(link.session, link.chatId);
      ok = true;
      if (mounted && (link.session.messages(link.chatId)?.isEmpty ?? true)) {
        unawaited(_load());
      }
      // The chat keeps the messages; the log only needs "contacted today".
      final last = crm.contact(contact.id)?.lastContactAt;
      if (last == null || daysFromToday(last) != 0) {
        await crm.log(contact.id, link.session.typeOf(link.chatId));
      }
    } catch (e) {
      debugPrint('$e');
      if (!mounted) return ok;
      if (link.session case final MetaSession s
          when !ok && e is ChatFailure && e.elsewhere) {
        await _replyElsewhere(s.inbox(link.chatId), e.message, text);
      } else {
        toast(
          context,
          ok
              ? tr(
                  'اتبعتت، بس متسجلتش في المتابعة',
                  'Sent, but not saved in the history',
                )
              : e is ChatFailure
              ? e.message
              : e is WaFailure && !RegExp('^(send|add):').hasMatch(e.message)
              ? tr(
                  'الرسالة متبعتتش. جرب تاني (${e.message})',
                  "The message wasn't sent. Try again (${e.message})",
                )
              : tr(
                  'مش متأكد إن الرسالة اتبعتت. بص على الشات الأول'
                      '${e is WaFailure ? ' (${e.message})' : ''}',
                  'Not sure the message was sent. Check the chat '
                      'first${e is WaFailure ? ' (${e.message})' : ''}',
                ),
        );
      }
    }
    return ok;
  }

  /// Meta refused the app, not the Page: its own inbox still takes the reply.
  Future<void> _replyElsewhere(Uri inbox, String why, String? text) async {
    final name = widget.contact.name;
    final yes = await confirm(
      context,
      tr(
        '$why\n\nتقدر ترد دلوقتي من صندوق رسايل الصفحة: '
            '${text == null ? '' : 'هنسخلك الرد، و'}افتح شات $name هناك'
            '${text == null ? '' : ' والصقه'}.',
        "$why\n\n"
            "You can reply now from the page's inbox: "
            "${text == null ? '' : "we'll copy the reply for you, then "}open "
            "the chat with $name "
            "there${text == null ? '' : ' and paste it'}.",
      ),
      text == null
          ? tr('افتح الرسايل', 'Open inbox')
          : tr('انسخ وافتح', 'Copy and open'),
    );
    if (!yes || !mounted) return;
    if (text != null) await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    await attempt(
      context,
      () => launchUrl(inbox, mode: LaunchMode.externalApplication),
    );
  }

  /// Files are being held over the chat.
  bool _over = false;

  /// On a keyboard Enter sends, and with Shift it is a new line.
  Widget _typing(ChatSession session, Widget box) => !onDesktop
      ? box
      : Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            final keys = HardwareKeyboard.instance;
            if ({
              LogicalKeyboardKey.enter,
              LogicalKeyboardKey.numpadEnter,
            }.contains(event.logicalKey)) {
              if (keys.isShiftPressed || _text.value.isComposingRangeValid) {
                return KeyEventResult.ignored;
              }
              _able(session, _sendText)?.call();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.keyV &&
                (keys.isControlPressed || keys.isMetaPressed)) {
              _able(session, _paste)?.call();
            }
            return KeyEventResult.ignored;
          },
          child: box,
        );

  Widget _recordingBar() => Row(
    children: [
      IconButton(
        tooltip: tr('امسح الفويس', 'Delete voice note'),
        icon: const Icon(Icons.delete_outline),
        onPressed: _dropVoice,
      ),
      Icon(Icons.mic, color: Theme.of(context).colorScheme.error),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          tr(
            'بيسجل  ${_seconds ~/ 60}:${'${_seconds % 60}'.padLeft(2, '0')}',
            'Recording  ${_seconds ~/ 60}:${'${_seconds % 60}'.padLeft(2, '0')}',
          ),
        ),
      ),
      IconButton.filled(
        tooltip: tr('ابعت الفويس', 'Send voice note'),
        icon: const Icon(Icons.send),
        onPressed: _sendVoice,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null) {
      return Center(
        child: EmptyState(
          Icons.chat_outlined,
          tr(
            'اربط الواتساب من تبويب "واتساب"، أو ماسنجر وانستجرام من '
                'الإعدادات، عشان الشات يظهر هنا.',
            'Link WhatsApp from the "WhatsApp" tab, or connect Messenger '
                'and Instagram from Settings, to see the chat here.',
          ),
        ),
      );
    }
    final session = link.session;
    final type = session.typeOf(link.chatId);
    final crm = Scope.watch(context);
    final hint = switch (session) {
      final WaSession s when crm.accounts.length > 1 => tr(
        'رسالة من ${crm.account(s.accountId)?.name}',
        'Message from ${crm.account(s.accountId)?.name}',
      ),
      MetaSession() => tr(
        'رسالة على ${type.label}',
        'Message on ${type.label}',
      ),
      _ => tr('اكتب رسالة', 'Write a message'),
    };
    var chat = _chat(link, hint);
    if (onDesktop) {
      chat = DropTarget(
        enable: ModalRoute.of(context)?.isCurrent ?? true,
        onDragEntered: (_) => setState(() => _over = true),
        onDragExited: (_) => setState(() => _over = false),
        onDragDone: (d) => _able(session, () => _dropped(d.files))?.call(),
        child: Stack(
          fit: StackFit.expand,
          children: [chat, if (_over) const _DropHint()],
        ),
      );
    }
    final links = _links;
    if (links.length < 2) return chat;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 8,
            children: [
              for (final l in links)
                ChoiceChip(
                  label: Text(l.session.typeOf(l.chatId).label),
                  selected: l.chatId == link.chatId,
                  onSelected: (_) {
                    _picked = l.session.typeOf(l.chatId);
                    _failed = false;
                    _count = 40;
                    _refresh();
                  },
                ),
            ],
          ),
        ),
        Expanded(child: chat),
      ],
    );
  }

  /// The chat is known but none of its messages came.
  Widget _nothing(WaSession session, ChatLink link) {
    final asking = session.asking.contains(link.chatId);
    final note = session.notes[link.chatId];
    if (note == 'no chat' && link.chat == null) {
      return Center(
        child: EmptyState(
          Icons.chat_outlined,
          tr('لسه مفيش رسايل', 'No messages yet'),
        ),
      );
    }
    // Until the page says how it went, nobody knows that there are none.
    if (session.status != LinkStatus.ready ||
        note == null ||
        note == 'loading') {
      return _Fetching(session, link.chat?.preview);
    }
    return Center(
      child: EmptyState(
        Icons.chat_outlined,
        asking
            ? tr(
                'بطلب رسايل الشات ده من موبايلك. افتح الواتساب على الموبايل '
                    'واستنى دقيقة.',
                "Asking your phone for this chat's messages. Open WhatsApp on "
                    "the phone and wait a minute.",
              )
            : tr(
                'واتساب مبعتش رسايل الشات ده للجهاز المربوط.',
                "WhatsApp didn't send this chat's messages to the linked device.",
              ),
        action: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (asking)
              const CircularProgressIndicator()
            else
              FilledButton(
                onPressed: _loading ? null : _load,
                child: Text(tr('اطلبها تاني', 'Ask again')),
              ),
            TextButton(
              onPressed: () => showOldChatSteps(context, widget.contact),
              child: Text(
                tr(
                  'هات الشات القديم من الواتساب',
                  'Bring the old chat from WhatsApp',
                ),
              ),
            ),
            const SizedBox(height: 16),
            // Tells from a screenshot what the page answered.
            Text(
              note,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chat(ChatLink link, String hint) {
    final session = link.session;
    final type = session.typeOf(link.chatId);
    final known = session.messages(link.chatId);
    final messages = known ?? const <Message>[];
    final cut =
        session.status == LinkStatus.needsLink ||
        session.status == LinkStatus.failed;
    final shown = _withOutgoing(link.chatId, messages);
    return Column(
      children: [
        Expanded(
          child: shown.isEmpty && known == null
              ? Center(
                  child: switch (session.status) {
                    LinkStatus.needsLink => EmptyState(
                      Icons.link_off,
                      tr(
                        'الواتساب مش مربوط. افتح تبويب "واتساب" واربطه.',
                        'WhatsApp isn\'t linked. Open the "WhatsApp" tab and link it.',
                      ),
                    ),
                    LinkStatus.failed => EmptyState(
                      Icons.cloud_off,
                      session.error ??
                          tr('مقدرتش أفتح الشات', "Couldn't open the chat"),
                      action: FilledButton(
                        onPressed: session.retry,
                        child: Text(tr('جرب تاني', 'Try again')),
                      ),
                    ),
                    _ when _failed => EmptyState(
                      Icons.error_outline,
                      tr('مقدرتش أجيب الشات', "Couldn't load the chat"),
                      action: FilledButton(
                        onPressed: _load,
                        child: Text(tr('جرب تاني', 'Try again')),
                      ),
                    ),
                    _ => _Fetching(session, link.chat?.preview),
                  },
                )
              : shown.isEmpty
              ? session is WaSession
                    ? _nothing(session, link)
                    : Center(
                        child: EmptyState(
                          Icons.chat_outlined,
                          tr('لسه مفيش رسايل', 'No messages yet'),
                        ),
                      )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: shown.length + 1,
                  itemBuilder: (context, i) {
                    if (i == shown.length) {
                      final all = session is WaSession
                          ? session.notes.containsKey(link.chatId)
                          : messages.length < _count - 10 ||
                                type == ActivityType.instagram;
                      if (all &&
                          session is WaSession &&
                          session.hasOld(link.chatId)) {
                        return const SizedBox();
                      }
                      if (session is WaSession &&
                          session.asking.contains(link.chatId)) {
                        return Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            tr(
                              'بجيب الأقدم. ممكن ياخد دقيقة.',
                              'Loading older messages. This may take a minute.',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12),
                          ),
                        );
                      }
                      return all
                          ? session is WaSession
                                ? Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      children: [
                                        Text(
                                          tr(
                                            'ده كل اللي واتساب بعته للجهاز '
                                                'المربوط. الأقدم هتلاقيه في الواتساب '
                                                'نفسه.',
                                            'This is all WhatsApp sent to the linked device. Older '
                                                'messages are in WhatsApp itself.',
                                          ),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        TextButton(
                                          onPressed: _loading ? null : _load,
                                          child: Text(
                                            tr('اطلبه تاني', 'Ask again'),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => showOldChatSteps(
                                            context,
                                            widget.contact,
                                          ),
                                          child: Text(
                                            tr(
                                              'هات الشات القديم من الواتساب',
                                              'Bring the old chat from WhatsApp',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox()
                          : TextButton(
                              onPressed: _loading
                                  ? null
                                  : () {
                                      _count += 60;
                                      _load();
                                    },
                              child: Text(tr('رسايل أقدم', 'Older messages')),
                            );
                    }
                    final m = shown[shown.length - 1 - i];
                    return _Bubble(
                      key: ValueKey(m.id),
                      message: m,
                      session: session,
                    );
                  },
                ),
        ),
        if (session is WaSession &&
            (session.status == LinkStatus.starting ||
                session.status == LinkStatus.syncing))
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              tr(
                'الواتساب بيفتح. ده آخر اللي كان في الشات، واللي تبعته هيخرج '
                    'أول ما يفتح.',
                'WhatsApp is opening. These are the last messages, and '
                    'whatever you send goes out as soon as it opens.',
              ),
              style: TextStyle(fontSize: 12),
            ),
          )
        else if (session is WaSession && cut)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      session.status == LinkStatus.failed
                          ? session.error ??
                                tr(
                                  'مقدرتش أفتح الواتساب',
                                  "Couldn't open WhatsApp",
                                )
                          : tr(
                              'الواتساب مش مربوط، فمش هتقدر تبعت أو تسمع فويس.',
                              "WhatsApp isn't linked, so you can't send messages or play voice notes.",
                            ),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _connect(session),
                    child: Text(
                      session.status == LinkStatus.failed
                          ? tr('جرب تاني', 'Try again')
                          : tr('اربط', 'Link'),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (session is WaSession && !session.online)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              tr(
                'الواتساب بيعيد الاتصال. الجديد هيظهر أول ما يوصل.',
                "WhatsApp is reconnecting. New messages will show once it's back.",
              ),
              style: TextStyle(fontSize: 12),
            ),
          ),
        // Out of the way of the keyboard.
        if (messages.isNotEmpty && View.of(context).viewInsets.bottom == 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ActionChip(
                avatar: const Icon(Icons.psychology_outlined, size: 18),
                label: Text(
                  tr(
                    'راجع الشات وقولي أعمل إيه',
                    'Review the chat and tell me what to do',
                  ),
                ),
                onPressed: _coach,
              ),
            ),
          ),
        if (session is MetaSession && _tooLate(messages))
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              tr(
                'فات 24 ساعة على آخر رسالة من العميل. ميتا غالباً هترفض الرد '
                    'من هنا؛ كلمه أو رد من Meta Business Suite.',
                "It's been 24 hours since the customer's last message. Meta "
                    "will probably refuse a reply from here. Call them or reply "
                    "from Meta Business Suite.",
              ),
              style: TextStyle(fontSize: 12),
            ),
          ),
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: _clock != null
                ? _recordingBar()
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: tr('رسايل جاهزة', 'Templates'),
                        icon: const Icon(Icons.bolt),
                        onPressed: _able(session, _sendTemplate),
                      ),
                      PopupMenuButton<VoidCallback>(
                        tooltip: tr('ملف أو عرض سعر', 'File or quote'),
                        icon: const Icon(Icons.attach_file),
                        enabled: !_sending,
                        onSelected: (action) => _able(session, action)?.call(),
                        itemBuilder: (_) => [
                          for (final (icon, label, action) in [
                            (
                              Icons.request_quote_outlined,
                              tr('عرض سعر', 'Quote'),
                              _sendQuote,
                            ),
                            (
                              Icons.folder_open,
                              tr(
                                'ملف من $deviceName',
                                'File from this $deviceName',
                              ),
                              _sendFiles,
                            ),
                          ])
                            PopupMenuItem(
                              value: action,
                              child: Row(
                                spacing: 12,
                                children: [Icon(icon), Text(label)],
                              ),
                            ),
                        ],
                      ),
                      Expanded(
                        child: _typing(
                          session,
                          TextField(
                            controller: _text,
                            minLines: 1,
                            maxLines: 5,
                            decoration: InputDecoration(
                              hintText: _thinking
                                  ? tr(
                                      'الـ AI بيكتب رد',
                                      'AI is writing a reply',
                                    )
                                  : hint,
                              isDense: true,
                              suffixIcon: ValueListenableBuilder(
                                valueListenable: _text,
                                builder: (context, value, icon) =>
                                    value.text.isEmpty
                                    ? icon!
                                    : const SizedBox(),
                                child: IconButton(
                                  tooltip: tr('اقترح رد', 'Suggest a reply'),
                                  icon: _thinking
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.auto_awesome),
                                  onPressed:
                                      !_sending &&
                                          !_thinking &&
                                          messages.isNotEmpty
                                      ? _suggest
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder(
                        valueListenable: _text,
                        builder: (context, value, _) {
                          final talk = value.text.trim().isEmpty;
                          return IconButton(
                            tooltip: talk
                                ? tr('سجّل فويس', 'Record a voice note')
                                : tr('ابعت', 'Send'),
                            icon: _sending
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(talk ? Icons.mic : Icons.send),
                            onPressed: _able(
                              session,
                              talk ? _record : _sendText,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _DropHint extends StatelessWidget {
  const _DropHint();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.all(12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: .92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.primary, width: 2),
        ),
        child: Text(
          tr('سيب الملف هنا', 'Drop the file here'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Meta lets a Page answer for a day after the customer last wrote.
bool _tooLate(List<Message> messages) {
  final last = messages.where((m) => !m.fromMe).lastOrNull;
  return last != null && DateTime.now().difference(last.time).inHours >= 24;
}

/// A text the user has sent that the chat does not list yet.
class _Outgoing {
  _Outgoing(this.chatId, this.text, this.before);
  final String chatId;
  final String text;

  /// The messages that were there already.
  final Set<String> before;
  Timer? gone;

  late final message = Message.fromMap({
    'id': 'outgoing ${identityHashCode(this)}',
    'fromMe': true,
    'kind': 'chat',
    'text': text,
    't': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'ack': 0,
  });
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message, required this.session});
  final Message message;
  final ChatSession session;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final m = message;
    return Align(
      alignment: m.fromMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        constraints: BoxConstraints(
          maxWidth: min(MediaQuery.sizeOf(context).width * .8, 480),
        ),
        decoration: BoxDecoration(
          color: m.fromMe ? colors.primaryContainer : colors.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            switch (m.kind) {
              MessageKind.chat => const SizedBox(),
              MessageKind.image || MessageKind.sticker => _Picture(m, session),
              _ when m.url != null => TextButton.icon(
                onPressed: () => attempt(
                  context,
                  () => launchUrl(
                    Uri.parse(m.url!),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(
                  tr('${m.kind.label} (افتح)', '${m.kind.label} (open)'),
                ),
              ),
              MessageKind.ptt || MessageKind.audio when session is WaSession =>
                _Voice(m, session as WaSession),
              MessageKind.video || MessageKind.document
                  when session is WaSession =>
                _Attachment(m, session as WaSession),
              _ => Text(m.kind.label),
            },
            if (m.text != null && m.text!.isNotEmpty)
              SelectableText(
                // Only what an exported chat says in place of a file is ours.
                m.id.startsWith('old:') ? shown(m.text!) : m.text!,
                textDirection: RegExp('[\u0600-\u06ff]').hasMatch(m.text!)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
              ),
            if (Assistant.isVoice(m) || Assistant.canSee(m))
              _Transcript(m, session),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatWhen(m.time),
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (m.fromMe) ...[
                  const SizedBox(width: 4),
                  Icon(
                    m.ack < 0
                        ? Icons.error_outline
                        : m.ack < 1
                        ? Icons.schedule
                        : m.ack == 1
                        ? Icons.done
                        : Icons.done_all,
                    size: 14,
                    color: m.ack >= 3 ? Colors.blue : colors.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What a voice note says or a picture or PDF shows, once asked for.
class _Transcript extends StatefulWidget {
  const _Transcript(this.message, this.session);
  final Message message;
  final ChatSession session;

  @override
  State<_Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<_Transcript> {
  bool _busy = false;

  Future<void> _hear() async {
    if (!aiIncluded(context)) return;
    setState(() => _busy = true);
    try {
      await Scope.read(context).assistant.hear(widget.session, widget.message);
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final assistant = Scope.read(context).assistant;
    return ListenableBuilder(
      listenable: assistant,
      builder: (context, _) => switch (assistant.heard(widget.message)) {
        final said? => SelectableText(said),
        _ => TextButton(
          onPressed: _busy ? null : _hear,
          child: Text(
            _busy
                ? tr('ثواني', 'One moment')
                : Assistant.isVoice(widget.message)
                ? tr('حوّله لكلام', 'Turn into text')
                : tr('اقراه بالـ AI', 'Read with AI'),
          ),
        ),
      },
    );
  }
}

class _Voice extends StatefulWidget {
  const _Voice(this.message, this.session);
  final Message message;
  final WaSession session;

  @override
  State<_Voice> createState() => _VoiceState();
}

class _VoiceState extends State<_Voice> {
  /// One at a time.
  static _VoiceState? _now;

  VideoPlayerController? _sound;
  bool _busy = false;

  @override
  void dispose() {
    if (_now == this) _now = null;
    _sound?.dispose().ignore();
    super.dispose();
  }

  void _show() {
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    final sound = _sound;
    if (sound != null && sound.value.isPlaying) return sound.pause();
    _now?._sound?.pause().ignore();
    _now = this;
    if (sound != null) {
      if (sound.value.isCompleted) await sound.seekTo(Duration.zero);
      return sound.play();
    }
    setState(() => _busy = true);
    VideoPlayerController? made;
    var here = false;
    try {
      final file = await ChatView.files.get(widget.session, widget.message);
      if (!mounted) return;
      here = true;
      made = VideoPlayerController.file(file);
      await preparePlayer(made);
      if (!mounted) return made.dispose().ignore();
      _sound = made..addListener(_show);
      // The user may have gone on to another one meanwhile.
      if (_now == this) await made.play();
    } catch (e) {
      debugPrint('Voice: $e');
      if (_sound == null) made?.dispose().ignore();
      if (mounted) {
        toast(
          context,
          here && onDesktop
              ? tr(
                  'الفويس نزل بس مش بيشتغل. اتأكد إن فيه سماعة متوصلة وجرب تاني',
                  "The voice note downloaded but won't play. Check that a "
                      "speaker is connected and try again",
                )
              : _notHere(tr('الفويس', 'The voice note'), e),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final sound = _sound?.value;
    final seconds = widget.message.seconds;
    final length =
        sound?.duration ??
        (seconds == null ? null : Duration(seconds: seconds));
    final started = sound != null && sound.position > Duration.zero;
    return TextButton.icon(
      onPressed: _busy ? null : _toggle,
      icon: _busy
          ? const SizedBox.square(
              dimension: 32,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          : Icon(
              sound?.isPlaying ?? false
                  ? Icons.pause_circle
                  : Icons.play_circle,
              size: 32,
            ),
      label: Text(
        _busy
            ? tr('بينزل', 'Downloading')
            : [
                widget.message.kind.label,
                if (started && !sound.isCompleted)
                  _clock(sound.position)
                else if (length != null && length > Duration.zero)
                  _clock(length),
              ].join('  '),
      ),
    );
  }
}

/// Why [what] could not be had, with the reason for a screenshot.
String _notHere(String what, Object e) {
  final said = switch (e) {
    TimeoutException() => 'timeout',
    WaFailure(:final message) => message,
    PlatformException(:final code) => 'player $code',
    _ => '${e.runtimeType}',
  };
  if (said == 'not ready') {
    return tr(
      'الواتساب مش متصل. لو مش مربوط اربطه، ولو بيفتح استنى وجرب تاني.',
      "WhatsApp isn't connected. If it isn't linked, link it. If "
          "it's opening, wait and try again.",
    );
  }
  return tr(
    '$what منزلش. افتح الواتساب على موبايلك وجرب تاني، ولو قديم اطلبه '
        'من العميل. (${said.length <= 60 ? said : said.substring(0, 60)})',
    "$what didn't download. Open WhatsApp on your phone and try "
        "again. If it's old, ask the customer to resend it. "
        "(${said.length <= 60 ? said : said.substring(0, 60)})",
  );
}

/// A video, played here, or a document, opened in the phone's own app.
class _Attachment extends StatefulWidget {
  const _Attachment(this.message, this.session);
  final Message message;
  final WaSession session;

  @override
  State<_Attachment> createState() => _AttachmentState();
}

class _AttachmentState extends State<_Attachment> {
  bool _busy = false;
  double _done = 0;

  Future<void> _open() async {
    final m = widget.message;
    final video = m.kind == MessageKind.video;
    setState(() {
      _busy = true;
      _done = 0;
    });
    try {
      final file = await ChatView.files.get(
        widget.session,
        m,
        onProgress: (done) {
          if (mounted) setState(() => _done = done);
        },
      );
      // Not over whatever the user went on to meanwhile.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (video) {
        Navigator.of(context)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => VideoPage(file),
                fullscreenDialog: onDesktop,
              ),
            )
            .ignore();
      } else if (!await ChatMedia.openOutside(file, mime: m.mime) && mounted) {
        toast(
          context,
          tr(
            'مفيش برنامج هنا يفتح الملف ده',
            "There's no app here that can open this file",
          ),
        );
      }
    } catch (e) {
      debugPrint('Media: $e');
      if (mounted) {
        toast(
          context,
          _notHere(
            video ? tr('الفيديو', 'The video') : tr('الملف', 'The file'),
            e,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final video = m.kind == MessageKind.video;
    final size = m.size;
    final seconds = m.seconds;
    // A document without words of its own is listed by its name already.
    final about = [
      if (seconds != null)
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      if (size != null)
        size < 1024 * 1024
            ? '${(size / 1024).ceil()} KB'
            : '${(size / 1024 / 1024).toStringAsFixed(1)} MB',
    ].join(' · ');
    return TextButton.icon(
      onPressed: _busy ? null : _open,
      icon: _busy
          ? SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                value: _done == 0 ? null : _done,
              ),
            )
          : Icon(video ? Icons.play_circle : Icons.file_open, size: 32),
      label: Text(
        _busy
            ? (_done == 0
                  ? tr('بينزل', 'Downloading')
                  : tr(
                      'بينزل ${(_done * 100).round()}%',
                      'Downloading ${(_done * 100).round()}%',
                    ))
            : [m.kind.label, if (about.isNotEmpty) about].join('  '),
      ),
    );
  }
}

class _Picture extends StatefulWidget {
  const _Picture(this.message, this.session);
  final Message message;
  final ChatSession session;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  /// The latest ones, so that scrolling back asks WhatsApp for nothing again.
  static final _had = <String, Uint8List>{};
  static Future<void> _line = Future.value();

  late Uint8List? _bytes = _had[widget.message.id];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // On a computer pictures show by themselves, one after the other. One that
    // does not come keeps its button.
    if (!onDesktop || _bytes != null || widget.session is! WaSession) return;
    _line = _line.then((_) async {
      if (mounted && _bytes == null && !_busy) await _load(asked: false);
    });
  }

  Future<void> _load({bool asked = true}) async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.session.media(widget.message);
      _bytes = bytes;
      _had[widget.message.id] = bytes;
      if (_had.length > 40) _had.remove(_had.keys.first);
    } catch (e) {
      debugPrint('$e');
      if (mounted && asked) {
        toast(context, tr('مقدرتش أفتح الصورة', "Couldn't open the picture"));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _bytes == null
      ? TextButton(
          onPressed: _busy ? null : _load,
          child: Text(
            _busy
                ? tr('ثواني', 'One moment')
                : tr(
                    '${widget.message.kind.label} (افتح)',
                    '${widget.message.kind.label} (open)',
                  ),
          ),
        )
      : GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            useRootNavigator: false,
            builder: (_) =>
                Dialog(child: InteractiveViewer(child: Image.memory(_bytes!))),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: Image.memory(_bytes!),
          ),
        );
}

/// Says what is being waited for, and for how long.
class _Fetching extends StatefulWidget {
  const _Fetching(this.session, this.preview);
  final ChatSession session;

  /// The last message, which is known before the chat is.
  final String? preview;

  @override
  State<_Fetching> createState() => _FetchingState();
}

class _FetchingState extends State<_Fetching> {
  final _since = DateTime.now();
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final opening = s is WaSession && s.status != LinkStatus.ready;
    int past(DateTime t) => DateTime.now().difference(t).inSeconds;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(
            opening
                ? tr('الواتساب بيفتح', 'WhatsApp is opening')
                : tr('بجيب الشات', 'Loading the chat'),
          ),
          if (widget.preview case final last?)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Text(
                tr('آخر رسالة: $last', 'Last message: $last'),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (s is WaSession && past(_since) >= 3)
            // Tells from a screenshot where the time goes.
            Text(
              [
                for (final e in s.marks.entries) '${e.key}${e.value}',
                opening ? 'now${past(s.started)}' : 'open${past(_since)}',
              ].join(' '),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 11),
            ),
        ],
      ),
    );
  }
}
