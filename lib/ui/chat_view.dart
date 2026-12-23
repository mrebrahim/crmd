import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../assistant.dart';
import '../models.dart';
import '../chats.dart';
import '../meta_hub.dart';
import '../text_utils.dart';
import '../wa_hub.dart';
import 'assistant_page.dart';
import 'common.dart';
import 'templates.dart';

/// The customer's chat, drawn by the app, whichever app it comes from.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.contact});
  final Contact contact;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();
  late final WhatsAppHub _hub = Scope.hubOf(context);
  late final MetaHub _meta = Scope.metaOf(context);
  late final Listenable _hubs = Listenable.merge([_hub, _meta]);
  late final Timer _poll;

  /// The one the user picked when there are several.
  ActivityType? _picked;
  int _count = 40;
  DateTime? _readUpTo;
  String? _opened;
  bool _loading = false;
  bool _failed = false;
  bool _sending = false;
  bool _thinking = false;

  @override
  void initState() {
    super.initState();
    _hubs.addListener(_refresh);
    // Meta does not call by itself; an open chat asks more often.
    _poll = Timer.periodic(const Duration(seconds: 12), (_) => _ask());
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _poll.cancel();
    _hubs.removeListener(_refresh);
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

  Future<void> _ask() async {
    final link = _link;
    if (link == null || _loading || _opened != link.chatId) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    if (link.session case final MetaSession s) {
      try {
        await s.refresh(link.chatId);
      } catch (e) {
        debugPrint('$e');
      }
    }
  }

  /// Opens the chat as soon as its session is ready.
  void _refresh() {
    if (!mounted) return;
    setState(() {});
    final link = _link;
    if (link == null || link.session.status != LinkStatus.ready) {
      _opened = null;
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
      _failed = true;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (!_failed) _refresh();
  }

  Future<void> _sendText() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    if (await _send((s, chatId) => s.send(chatId, text), text)) _text.clear();
  }

  /// Puts the assistant's draft in the box; sending it stays with the user.
  Future<void> _suggest() async {
    final link = _link;
    final messages = link?.session.messages(link.chatId);
    if (link == null || messages == null || messages.isEmpty || _thinking) {
      return;
    }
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
        toast(context, 'مش لاقي الإجابة في معلوماتك. راجع الرد قبل ما تبعته');
      }
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    } finally {
      if (mounted) setState(() => _thinking = false);
    }
  }

  Future<void> _sendFiles() async {
    final List<Attachment> files;
    try {
      files = await pickAttachments(context);
    } catch (e) {
      debugPrint('$e');
      if (mounted) toast(context, 'مقدرتش أفتح الملف');
      return;
    }
    if (files.isEmpty || !mounted) return;
    final names = files.map((f) => f.name).join('\n');
    if (!await confirm(
      context,
      'تبعت لـ ${widget.contact.name}؟\n$names',
      'ابعت',
    )) {
      return;
    }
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
    final crm = Scope.read(context);
    final contact = widget.contact;
    setState(() => _sending = true);
    var ok = false;
    try {
      await action(link.session, link.chatId);
      ok = true;
      if (link.session.messages(link.chatId)?.isEmpty ?? true) {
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
        setState(() => _sending = false);
        await _replyElsewhere(s.inbox(link.chatId), e.message, text);
      } else {
        toast(
          context,
          ok
              ? 'اتبعتت، بس متسجلتش في المتابعة'
              : e is ChatFailure
              ? e.message
              : 'مش متأكد إن الرسالة اتبعتت. بص على الشات الأول',
        );
      }
    }
    if (mounted) setState(() => _sending = false);
    return ok;
  }

  /// Meta refused the app, not the Page: its own inbox still takes the reply.
  Future<void> _replyElsewhere(Uri inbox, String why, String? text) async {
    final name = widget.contact.name;
    final yes = await confirm(
      context,
      '$why\n\nتقدر ترد دلوقتي من صندوق رسايل الصفحة: '
      '${text == null ? '' : 'هنسخلك الرد، و'}افتح شات $name هناك'
      '${text == null ? '' : ' والصقه'}.',
      text == null ? 'افتح الرسايل' : 'انسخ وافتح',
    );
    if (!yes || !mounted) return;
    if (text != null) await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    await attempt(
      context,
      () => launchUrl(inbox, mode: LaunchMode.externalApplication),
    );
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null) {
      return const Center(
        child: EmptyState(
          Icons.chat_outlined,
          'اربط الواتساب من تبويب "واتساب"، أو ماسنجر وانستجرام من '
          'الإعدادات، عشان الشات يظهر هنا.',
        ),
      );
    }
    final session = link.session;
    final type = session.typeOf(link.chatId);
    final crm = Scope.watch(context);
    final hint = switch (session) {
      final WaSession s when crm.accounts.length > 1 =>
        'رسالة من ${crm.account(s.accountId)?.name}',
      MetaSession() => 'رسالة على ${type.label}',
      _ => 'اكتب رسالة',
    };
    final chat = _chat(link, hint);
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

  Widget _chat(ChatLink link, String hint) {
    final session = link.session;
    final type = session.typeOf(link.chatId);
    final messages = session.messages(link.chatId);
    final ready = !_sending && session.status == LinkStatus.ready;
    if (messages == null) {
      return Center(
        child: switch (session.status) {
          LinkStatus.needsLink => const EmptyState(
            Icons.link_off,
            'الواتساب مش مربوط. افتح تبويب "واتساب" واربطه.',
          ),
          LinkStatus.failed => EmptyState(
            Icons.cloud_off,
            session.error ?? 'مقدرتش أفتح الشات',
            action: FilledButton(
              onPressed: session.retry,
              child: const Text('جرب تاني'),
            ),
          ),
          _ when _failed => EmptyState(
            Icons.error_outline,
            'مقدرتش أجيب الشات',
            action: FilledButton(
              onPressed: _load,
              child: const Text('جرب تاني'),
            ),
          ),
          _ => const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('بجيب الشات'),
            ],
          ),
        },
      );
    }
    return Column(
      children: [
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: EmptyState(Icons.chat_outlined, 'لسه مفيش رسايل'),
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length + 1,
                  itemBuilder: (context, i) {
                    if (i == messages.length) {
                      return messages.length < _count - 10 ||
                              type == ActivityType.instagram
                          ? const SizedBox()
                          : TextButton(
                              onPressed: _loading
                                  ? null
                                  : () {
                                      _count += 60;
                                      _load();
                                    },
                              child: const Text('رسايل أقدم'),
                            );
                    }
                    final m = messages[messages.length - 1 - i];
                    return _Bubble(
                      key: ValueKey(m.id),
                      message: m,
                      session: session,
                    );
                  },
                ),
        ),
        if (session is MetaSession && _tooLate(messages))
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              'فات 24 ساعة على آخر رسالة من العميل. ميتا غالباً هترفض الرد '
              'من هنا؛ كلمه أو رد من Meta Business Suite.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'رسايل جاهزة',
                  icon: const Icon(Icons.bolt),
                  onPressed: ready ? _sendTemplate : null,
                ),
                IconButton(
                  tooltip: 'ابعت ملف',
                  icon: const Icon(Icons.attach_file),
                  onPressed: ready ? _sendFiles : null,
                ),
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(
                      hintText: _thinking ? 'الـ AI بيكتب رد' : hint,
                      isDense: true,
                      suffixIcon: ValueListenableBuilder(
                        valueListenable: _text,
                        builder: (context, value, icon) =>
                            value.text.isEmpty ? icon! : const SizedBox(),
                        child: IconButton(
                          tooltip: 'اقترح رد',
                          icon: _thinking
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.auto_awesome),
                          onPressed: ready && !_thinking && messages.isNotEmpty
                              ? _suggest
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'ابعت',
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  onPressed: ready ? _sendText : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Meta lets a Page answer for a day after the customer last wrote.
bool _tooLate(List<Message> messages) {
  final last = messages.where((m) => !m.fromMe).lastOrNull;
  return last != null && DateTime.now().difference(last.time).inHours >= 24;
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
      alignment: m.fromMe
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .8,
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
                label: Text('${m.kind.label} (افتح)'),
              ),
              MessageKind.ptt || MessageKind.audio when session is WaSession =>
                _Voice(m, session as WaSession),
              _ => Text(m.kind.label),
            },
            if (Assistant.isVoice(m)) _Transcript(m, session),
            if (m.text != null && m.text!.isNotEmpty)
              SelectableText(
                m.text!,
                textDirection: RegExp('[\u0600-\u06ff]').hasMatch(m.text!)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
              ),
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
                    m.ack < 1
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

/// What is said in a voice note, once asked for.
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
          child: Text(_busy ? 'بسمعه' : 'حوّله لكلام'),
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
  late final StreamSubscription<String> _ended;
  bool _playing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ended = widget.session.played.listen((id) {
      if (mounted && id == widget.message.id) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _ended.cancel();
    if (_playing) widget.session.stop().ignore();
    super.dispose();
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      if (_playing) {
        await widget.session.stop();
      } else {
        await widget.session.play(widget.message.id);
      }
      _playing = !_playing;
    } catch (e) {
      debugPrint('$e');
      if (mounted) toast(context, 'مقدرتش أشغل الصوت');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _busy ? null : _toggle,
    icon: Icon(_playing ? Icons.stop_circle : Icons.play_circle, size: 32),
    label: Text(_busy ? 'ثواني' : widget.message.kind.label),
  );
}

class _Picture extends StatefulWidget {
  const _Picture(this.message, this.session);
  final Message message;
  final ChatSession session;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  Uint8List? _bytes;
  bool _busy = false;

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      _bytes = await widget.session.media(widget.message);
    } catch (e) {
      debugPrint('$e');
      if (mounted) toast(context, 'مقدرتش أفتح الصورة');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _bytes == null
      ? TextButton(
          onPressed: _busy ? null : _load,
          child: Text(_busy ? 'ثواني' : '${widget.message.kind.label} (افتح)'),
        )
      : GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) =>
                Dialog(child: InteractiveViewer(child: Image.memory(_bytes!))),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: Image.memory(_bytes!),
          ),
        );
}
