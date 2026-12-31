import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'assistant.dart';
import 'chats.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'platform/folders.dart';
import 'store.dart';
import 'text_utils.dart';
import 'wa_hub.dart';
import 'words.dart';

/// Text with what people write in more than one way made alike.
String fold(String s) =>
    latinDigits(s)
        .toLowerCase()
        .replaceAll(RegExp('[\u064b-\u0652\u0640]'), '')
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// What the finder remembers: on this phone only, and not in its backups.
class FinderMemory {
  Future<File> get _file async =>
      File('${(await privateFolder()).path}/finder.json');

  Future<Map<String, dynamic>?> read() async {
    final file = await _file;
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> write(Map<String, dynamic> all) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    await part.writeAsString(jsonEncode(all));
    await part.rename(file.path);
  }
}

typedef Found = ({bool sure, String why});

/// Something the user asked the assistant to look for, and who it was.
class SmartFilter {
  SmartFilter(this.ask);
  SmartFilter.fromMap(Map<String, dynamic> m) : ask = m['ask'] as String {
    seen.addAll((m['seen'] as Map).cast<String, int>());
    for (final MapEntry(:key, :value) in (m['found'] as Map).entries) {
      found[key as String] = (
        sure: value['sure'] == true,
        why: value['why'] as String,
      );
    }
  }

  final String ask;
  final found = <String, Found>{};

  /// How much was known of each customer when they were looked at.
  final seen = <String, int>{};

  Map<String, dynamic> get map => {
    'ask': ask,
    'seen': seen,
    'found': {
      for (final e in found.entries)
        e.key: {'sure': e.value.sure, 'why': e.value.why},
    },
  };
}

/// Finds customers by what they are: by a word anywhere in what is known of
/// them, or by a description that the assistant goes by.
class Finder extends ChangeNotifier {
  Finder(this.crm, this.hub, this.meta, {FinderMemory? memory})
    : _memory = memory ?? FinderMemory();

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;
  final FinderMemory _memory;

  /// The newest first.
  final filters = <SmartFilter>[];
  SmartFilter? active;

  /// The kinds of customers the assistant came upon, and how much was known of
  /// each customer when they were put in one or in none.
  final _sections = <SmartFilter>[];
  final _sorted = <String, int>{};

  /// The largest first.
  List<SmartFilter> get sections =>
      _sections.where((s) => people(s).isNotEmpty).toList()
        ..sort((a, b) => people(b).length.compareTo(people(a).length));
  bool get isSorted => _sorted.isNotEmpty;

  /// The customers of a filter or a section, as they are now.
  List<Contact> people(SmartFilter f) => [
    for (final id in f.found.keys)
      if (crm.contact(id) case final c? when c.status != Status.ignored) c,
  ];

  /// Those the assistant has not sorted yet.
  int get unsorted => crm.contacts
      .where((c) => c.status != Status.ignored && !_sorted.containsKey(c.id))
      .length;

  /// Those it could not tell anything of.
  int get unclear {
    final placed = {for (final s in _sections) ...s.found.keys};
    return crm.contacts
        .where(
          (c) =>
              c.status != Status.ignored &&
              _sorted.containsKey(c.id) &&
              !placed.contains(c.id),
        )
        .length;
  }

  /// What is going on, null when nothing is.
  String? step;

  /// By WhatsApp chat: what the customers wrote about themselves.
  final _profiles = <String, String>{};
  final _words = <String, String>{};
  DateTime? _indexed;
  Future<void>? _reading;
  int _round = 0;
  bool _disposed = false;

  static const _atOnce = 50, _most = 600;
  static const profilesAtOnce = 100;

  Future<void> load() => _reading ??= () async {
    try {
      final kept = await _memory.read();
      if (kept == null || _disposed) return;
      filters.addAll([
        for (final f in kept['filters'] as List)
          SmartFilter.fromMap(f as Map<String, dynamic>),
      ]);
      if (kept['sections'] case final Map s) {
        _sorted.addAll((s['seen'] as Map).cast<String, int>());
        _sections.addAll([
          for (final f in s['groups'] as List)
            SmartFilter.fromMap(f as Map<String, dynamic>),
        ]);
      }
      _profiles.addAll((kept['profiles'] as Map).cast<String, String>());
      _tell();
    } catch (e) {
      debugPrint('Finder: $e');
    }
  }();

  late Future<void> _saving = Future.value();
  void _save() {
    final chats = {for (final c in crm.contacts) ?c.waId};
    final ids = {for (final c in crm.contacts) c.id};
    if (crm.loaded) {
      _profiles.removeWhere((id, _) => !chats.contains(id));
      _sorted.removeWhere((id, _) => !ids.contains(id));
      for (final f in [...filters, ..._sections]) {
        f.seen.removeWhere((id, _) => !ids.contains(id));
        f.found.removeWhere((id, _) => !ids.contains(id));
      }
    }
    final all = {
      'filters': [
        for (final f in filters) {...f.map},
      ],
      'profiles': {..._profiles},
      'sections': {
        'seen': _sorted,
        'groups': [for (final s in _sections) s.map],
      },
    };
    // As it is now: it may change before it is written.
    final text = jsonDecode(jsonEncode(all)) as Map<String, dynamic>;
    _saving = _saving
        .then((_) => _memory.write(text))
        .catchError((Object e) => debugPrint('Finder: $e'));
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  /// Another user may sign in next.
  void forget() {
    stop();
    active = null;
    filters.clear();
    _sections.clear();
    _sorted.clear();
    _profiles.clear();
    _words.clear();
    _indexed = null;
    _saving = _saving
        .then((_) => _memory.write({'filters': [], 'profiles': {}}))
        .catchError((Object e) => debugPrint('Finder: $e'));
    _tell();
  }

  void show(SmartFilter? f) {
    active = f;
    _tell();
  }

  bool isSection(SmartFilter f) => _sections.contains(f);

  void remove(SmartFilter f) {
    if (active == f) {
      stop();
      active = null;
    }
    filters.remove(f);
    _save();
    _tell();
  }

  void stop() {
    _round++;
    step = null;
    _tell();
  }

  String? profile(Contact c) => switch (_profiles[c.waId]) {
    '' => null,
    final text => text,
  };

  Future<List<Message>> _chat(Contact c) async {
    final link = chatsWith(hub, meta, c).firstOrNull;
    if (link == null) return const [];
    return link.session is WaSession
        ? await (link.session as WaSession).known(link.chatId)
        : link.session.messages(link.chatId) ?? const [];
  }

  /// Makes the chats ready to be searched for a word.
  Future<void> index() async {
    final last = _indexed;
    if (last != null && DateTime.now().difference(last).inMinutes < 2) return;
    _indexed = DateTime.now();
    await load();
    for (final c in crm.contacts.toList()) {
      final said = [for (final m in await _chat(c)) ?m.text].join('\n');
      if (_disposed || _indexed == null) return;
      said.isEmpty ? _words.remove(c.id) : _words[c.id] = fold(said);
    }
    _tell();
  }

  /// Where [query] is in what is known of [c]; null when it is not there.
  /// Empty for what the list shows anyway.
  String? where(Contact c, String query) {
    final q = fold(query);
    if (q.isEmpty) return '';
    final digits = q
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp('^0+'), '');
    if ([
          c.name,
          c.job,
          c.company,
        ].any((v) => v != null && fold(v).contains(q)) ||
        digits.length >= 3 && (c.phone?.contains(digits) ?? false)) {
      return '';
    }
    if (c.text('about') case final notes? when fold(notes).contains(q)) {
      return tr('في البيانات', 'In their details');
    }
    if (profile(c) case final own? when fold(own).contains(q)) {
      return tr(
        'في البروفايل: ${own.replaceAll('\n', ' · ')}',
        'In their profile: ${own.replaceAll('\n', ' · ')}',
      );
    }
    // One or two letters are in every chat.
    if (q.length > 2 && (_words[c.id]?.contains(q) ?? false)) {
      return tr('في الشات', 'In the chat');
    }
    return null;
  }

  /// What the assistant gets to see of a customer.
  Future<String> _describe(Contact c) async {
    final all = await _chat(c);
    // Who somebody is, is said at the beginning; what they want, at the end.
    final lines = all.length > 18
        ? [...all.take(8), ...all.skip(all.length - 10)]
        : all;
    final chat = StringBuffer();
    for (final m in lines) {
      final text = m.text ?? crm.assistant.heard(m);
      if (text == null || text.isEmpty || chat.length > 900) continue;
      final short = text.length > 120 ? text.substring(0, 120) : text;
      chat.write(
        '${m.fromMe ? 'إحنا' : 'العميل'}: ${short.replaceAll('\n', ' ')}\n',
      );
    }
    return Assistant.hideNumbers(
      [
        if (!c.nameless) 'الاسم: ${c.name}',
        if (c.waName case final own? when own != c.name) 'اسمه عندنا: $own',
        if (c.subtitle.isNotEmpty) 'الشغل: ${c.subtitle}',
        if (c.text('about') case final notes?) 'ملاحظات: $notes',
        if (profile(c) case final own?) 'البروفايل: $own',
        if (chat.isNotEmpty) 'الشات:\n$chat',
      ].join('\n'),
    );
  }

  /// Looks for [ask] among the customers. Those looked at before are only
  /// looked at again when much more is known of them.
  Future<void> search(String ask) async {
    final asked = ask.trim();
    if (asked.isEmpty || step != null) return;
    final round = ++_round;
    step = tr('بجهّز بيانات العملاء', "Preparing your customers' details");
    _tell();
    await load();
    if (round != _round) return;
    final f =
        filters.where((f) => fold(f.ask) == fold(asked)).firstOrNull ??
        SmartFilter(asked);
    filters
      ..remove(f)
      ..insert(0, f);
    if (filters.length > 8) filters.removeRange(8, filters.length);
    active = f;
    try {
      await _go(f, round, crm.contacts);
    } finally {
      _end(round);
    }
  }

  void _end(int round) {
    _save();
    if (round != _round) return;
    step = null;
    _tell();
  }

  /// Sorts the customers into kinds. Those sorted before stay where they are,
  /// unless much more is known of them, or [anew].
  Future<void> sort({bool anew = false}) async {
    if (step != null) return;
    final round = ++_round;
    step = tr('بجهّز بيانات العملاء', "Preparing your customers' details");
    _tell();
    await load();
    if (round != _round) return;
    if (anew) {
      if (_sections.contains(active)) active = null;
      _sections.clear();
      _sorted.clear();
    }
    try {
      await _sort(round, crm.contacts);
    } finally {
      _end(round);
    }
  }

  Future<void> _sort(int round, Iterable<Contact> among) => _each(
    round,
    among,
    _sorted,
    tr('بقسّم العملاء', 'Grouping your customers'),
    (some, texts) async {
      final groups = await crm.assistant.sort([
        for (final s in _sections) s.ask,
      ], texts);
      return () {
        for (final s in _sections) {
          for (final c in some) {
            s.found.remove(c.id);
          }
        }
        for (final g in groups) {
          var s = _sections
              .where((s) => fold(s.ask) == fold(g.name))
              .firstOrNull;
          if (s == null) _sections.add(s = SmartFilter(g.name));
          for (final x in g.people) {
            s.found[some[x.n].id] = (sure: x.sure, why: x.why);
          }
        }
      };
    },
  );

  Future<void> _go(SmartFilter f, int round, Iterable<Contact> among) => _each(
    round,
    among,
    f.seen,
    tr('بدوّر على "${f.ask}"', 'Searching for "${f.ask}"'),
    (some, texts) async {
      final found = await crm.assistant.find(f.ask, texts);
      return () {
        for (final c in some) {
          f.found.remove(c.id);
        }
        for (final x in found) {
          f.found[some[x.n].id] = (sure: x.sure, why: x.why);
        }
      };
    },
  );

  /// Goes through those of [among] that [seen] does not cover, some at a time.
  /// What [ask] returns puts its answer in place, unless it came too late.
  Future<void> _each(
    int round,
    Iterable<Contact> among,
    Map<String, int> seen,
    String doing,
    Future<void Function()> Function(List<Contact> some, List<String> texts)
    ask,
  ) async {
    final people = <(Contact, String)>[];
    for (final c in among.toList()) {
      if (c.status == Status.ignored) continue;
      final text = await _describe(c);
      final before = seen[c.id];
      if (round != _round) return;
      if (text.isEmpty) {
        // Nothing to go by yet; it counts as looked at.
        seen[c.id] ??= 0;
        continue;
      }
      if (before != null && text.length < before * 1.5 + 40) continue;
      people.add((c, text));
    }
    people.sort((a, b) => b.$1.createdAt.compareTo(a.$1.createdAt));
    final all = people.take(_most).toList();
    for (var i = 0; i < all.length && round == _round; i += _atOnce) {
      step = tr('$doing: $i من ${all.length}', '$doing: $i of ${all.length}');
      _tell();
      final some = all.skip(i).take(_atOnce).toList();
      final put = await ask(
        [for (final (c, _) in some) c],
        [for (final (_, text) in some) text],
      );
      if (round != _round) return;
      put();
      for (final (c, text) in some) {
        seen[c.id] = text.length;
      }
      _save();
      _tell();
    }
  }

  /// Customers whose profile nobody read yet, on a WhatsApp that is open.
  /// Those the filter found already do not need it.
  List<Contact> get unread =>
      _unread(_sections.contains(active) ? _sections : [?active]);

  /// The same for the sections.
  List<Contact> get unreadUnclear => _unread(_sections);

  List<Contact> _unread(List<SmartFilter> among) => [
    for (final c in crm.contacts)
      if (c.status != Status.ignored &&
          c.waId != null &&
          !_profiles.containsKey(c.waId) &&
          !(among.any((f) => f.found[c.id]?.sure ?? false)))
        if (hub.chatWith(c)?.session case final s?
            when s.status == LinkStatus.ready)
          c,
  ];

  /// What people write when they write nothing.
  static final _nothing = RegExp(
    r'^(hey there.*whatsapp.*|available|busy|متاح|مشغول|مرحب.*واتساب.*'
    r'|[^\p{L}\p{N}]*)$',
    caseSensitive: false,
    unicode: true,
  );

  /// Reads profiles, one at a time as a person would, then has the assistant
  /// look again at those that said something.
  Future<void> readProfiles({bool sorting = false}) async {
    if (step != null) return;
    final sections = sorting || _sections.contains(active);
    final round = ++_round;
    final f = active;
    final all = (sections ? unreadUnclear : unread)
        .take(profilesAtOnce)
        .toList();
    final told = <Contact>[];
    var failed = 0;
    try {
      for (final (i, c) in all.indexed) {
        step = tr(
          'بقرا البروفايلات: $i من ${all.length}',
          'Reading profiles: $i of ${all.length}',
        );
        _tell();
        final session = hub.chatWith(c)?.session;
        if (session is! WaSession) continue;
        try {
          final p = await session.profile(c.waId!);
          failed = 0;
          final parts = {
            for (final k in const ['name', 'about', 'business'])
              if (p[k] case final String s
                  when !_nothing.hasMatch(s.trim()) && s.trim() != c.name)
                s.trim(),
          };
          _profiles[c.waId!] = parts.join('\n');
          if (parts.isNotEmpty) told.add(c);
        } catch (e) {
          debugPrint('Profile: $e');
          if (++failed == 3) {
            throw ChatFailure(
              tr(
                'الواتساب مش بيرد. جرب بعد شوية',
                "WhatsApp isn't responding. Try again in a while",
              ),
            );
          }
        }
        if (round != _round) return;
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (round != _round) return;
      }
      if (told.isEmpty || !sections && f == null) return;
      // What is new is little text, yet it may say it all.
      final seen = sections ? _sorted : f!.seen;
      for (final c in told) {
        seen.remove(c.id);
      }
      await (sections ? _sort(round, told) : _go(f!, round, told));
    } finally {
      _end(round);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _round++;
    super.dispose();
  }
}
