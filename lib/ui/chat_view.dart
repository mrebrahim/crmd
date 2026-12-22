import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../text_utils.dart';
import '../wa_hub.dart';
import 'common.dart';
import 'templates.dart';

/// The customer's WhatsApp chat, drawn by the app.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.contact});
  final Contact contact;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();
  late final WhatsAppHub _hub = Scope.hubOf(context);
  int _count = 40;
  DateTime? _readUpTo;
  String? _opened;
  bool _loading = false;
  bool _failed = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _hub.addListener(_refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _hub.removeListener(_refresh);
    _text.dispose();
    super.dispose();
  }

  /// Opens the chat as soon as its session is ready.
  void _refresh() {
    if (!mounted) return;
    setState(() {});
    final link = _hub.chatWith(widget.contact);
    if (link == null || link.session.status != WaStatus.ready) {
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
    final link = _hub.chatWith(widget.contact);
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
    if (await _send((s, chatId) => s.send(chatId, text))) _text.clear();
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
    });
  }

  Future<bool> _send(
    Future<void> Function(WaSession session, String chatId) action,
  ) async {
    final link = _hub.chatWith(widget.contact);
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
        await crm.log(contact.id, ActivityType.whatsapp);
      }
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          ok
              ? 'اتبعتت، بس متسجلتش في المتابعة'
              : 'مش متأكد إن الرسالة اتبعتت. بص على الشات الأول',
        );
      }
    }
    if (mounted) setState(() => _sending = false);
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final link = _hub.chatWith(widget.contact);
    if (link == null) {
      return const Center(
        child: EmptyState(
          Icons.chat_outlined,
          'اربط الواتساب من تبويب "واتساب" عشان الشات يظهر هنا.',
        ),
      );
    }
    final session = link.session;
    final messages = session.messages(link.chatId);
    final ready = !_sending && session.status == WaStatus.ready;
    if (messages == null) {
      return Center(
        child: switch (session.status) {
          WaStatus.needsLink => const EmptyState(
            Icons.link_off,
            'الواتساب مش مربوط. افتح تبويب "واتساب" واربطه.',
          ),
          WaStatus.failed => EmptyState(
            Icons.cloud_off,
            session.error ?? 'مقدرتش أفتح الواتساب',
            action: FilledButton(
              onPressed: () => _hub.retry(session),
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
              Text('بجيب الشات من الواتساب'),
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
                      return messages.length < _count - 10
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
                      hintText: Scope.watch(context).accounts.length > 1
                          ? 'رسالة من ${Scope.watch(context).account(session.accountId)?.name}'
                          : 'اكتب رسالة',
                      isDense: true,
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

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message, required this.session});
  final WaMessage message;
  final WaSession session;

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
              WaKind.chat => const SizedBox(),
              WaKind.ptt || WaKind.audio => _Voice(m, session),
              WaKind.image || WaKind.sticker => _Picture(m, session),
              _ => Text(m.kind.label),
            },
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

class _Voice extends StatefulWidget {
  const _Voice(this.message, this.session);
  final WaMessage message;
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
  final WaMessage message;
  final WaSession session;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  Uint8List? _bytes;
  bool _busy = false;

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      _bytes = await widget.session.image(widget.message.id);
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
