import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'auto_reply.dart';
import 'broadcaster.dart';
import 'channels.dart';
import 'desk.dart';
import 'finder.dart';
import 'guide.dart';
import 'chat_export.dart';
import 'meta_hub.dart';
import 'platform/device.dart';
import 'platform/page_host.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'ui/brand.dart';
import 'ui/contact_page.dart';
import 'ui/home.dart';
import 'ui/old_chat.dart';
import 'wa_hub.dart';
import 'words.dart';

class Scope extends InheritedNotifier<Crm> {
  const Scope({
    super.key,
    required Crm crm,
    required this.hub,
    required this.meta,
    required this.replies,
    required this.broadcaster,
    required this.finder,
    required this.launcher,
    required this.desk,
    required this.guide,
    required this.auto,
    required this.signOut,
    required super.child,
  }) : super(notifier: crm);

  final WhatsAppHub hub;
  final MetaHub meta;
  final ReplyWatch replies;
  final Broadcaster broadcaster;
  final Finder finder;
  final Launcher launcher;
  final Desk desk;
  final Guide? guide;
  final AutoReply? auto;
  final Future<void> Function() signOut;

  /// Rebuilds the caller whenever the data changes.
  static Crm watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Scope>()!.notifier!;

  static Scope _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Scope>()!;

  static Crm read(BuildContext context) => _of(context).notifier!;
  static WhatsAppHub hubOf(BuildContext context) => _of(context).hub;
  static MetaHub metaOf(BuildContext context) => _of(context).meta;
  static ReplyWatch repliesOf(BuildContext context) => _of(context).replies;
  static Broadcaster broadcasterOf(BuildContext context) =>
      _of(context).broadcaster;
  static Finder finderOf(BuildContext context) => _of(context).finder;
  static Launcher launcherOf(BuildContext context) => _of(context).launcher;
  static Guide? guideOf(BuildContext context) => _of(context).guide;
  static AutoReply? autoOf(BuildContext context) => _of(context).auto;
  static Desk deskOf(BuildContext context) => _of(context).desk;
  static Future<void> Function() signOutOf(BuildContext context) =>
      _of(context).signOut;
}

class App extends StatefulWidget {
  const App({
    super.key,
    required this.crm,
    required this.hub,
    required this.meta,
    required this.replies,
    required this.launcher,
    required this.onSignOut,
    required this.gate,
    this.shared,
    this.finds,
    this.guide,
    this.auto,
    this.desk,
  });

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;
  final ReplyWatch replies;
  final SharedChats? shared;
  final FinderMemory? finds;
  final Launcher launcher;

  /// Knows whether the program was explained yet; without it nothing is.
  final Guide? guide;

  /// Answers customers by itself; only a computer has it.
  final AutoReply? auto;

  /// The tour moves the window from outside through this.
  final Desk? desk;
  final Future<void> Function() onSignOut;

  /// Decides between the login page and the app itself.
  final Widget Function(Widget home) gate;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  final _navigator = GlobalKey<NavigatorState>();
  late final _broadcaster = Broadcaster(widget.crm, widget.hub, widget.meta);
  late final _finder = Finder(
    widget.crm,
    widget.hub,
    widget.meta,
    memory: widget.finds,
  );
  late final _desk = widget.desk ?? Desk();
  String? _tapped;

  @override
  void initState() {
    super.initState();
    language.addListener(_speak);
    widget.crm.addListener(_openTapped);
    widget.crm.addListener(_openShared);
    widget.shared?.addListener(_openShared);
    widget.crm.reminders.init((contactId) {
      _tapped = contactId;
      _openTapped();
    });
  }

  /// Words are not something a widget listens to, so each one is drawn again.
  /// What is open or half written stays as it is.
  void _speak() {
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    again(context as Element);
    widget.crm.remindAgain();
  }

  @override
  void dispose() {
    language.removeListener(_speak);
    widget.crm.removeListener(_openTapped);
    widget.crm.removeListener(_openShared);
    widget.shared?.removeListener(_openShared);
    _finder.dispose();
    if (widget.desk == null) _desk.dispose();
    super.dispose();
  }

  /// So may a chat that was shared from WhatsApp.
  void _openShared() {
    final shared = widget.shared;
    if (shared == null || shared.value.isEmpty || !widget.crm.loaded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final chat in shared.take()) {
        _navigator.currentState?.push(
          MaterialPageRoute<void>(builder: (_) => OldChatPage(chat)),
        );
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// A tapped notification may arrive before the data does.
  void _openTapped() {
    final id = _tapped;
    if (id == null || !widget.crm.loaded) return;
    _tapped = null;
    if (widget.crm.contact(id) == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (onDesktop) {
        _navigator.currentState?.popUntil((r) => r.isFirst);
        return _desk.open(id);
      }
      _navigator.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => ContactPage(id: id)),
      );
    });
  }

  void _find() {
    if (!widget.crm.loaded) return;
    _navigator.currentState?.popUntil((r) => r.isFirst);
    _desk.find();
  }

  /// The home itself stays; only what was opened from it closes.
  void _escape() => _navigator.currentState?.maybePop().ignore();

  Widget _keys(Widget child) => !onDesktop
      ? child
      : CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _find,
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _find,
            const SingleActivator(LogicalKeyboardKey.escape): _escape,
          },
          child: child,
        );

  ThemeData _theme(Brightness brightness) {
    final colors = ColorScheme.fromSeed(
      seedColor: Brand.cobalt,
      brightness: brightness,
      primary: brightness == Brightness.light ? Brand.cobalt : null,
    );
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const roomy = Size(64, 50);
    const label = TextStyle(
      fontFamily: 'Cairo',
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );
    return ThemeData(
      colorScheme: colors,
      fontFamily: 'Cairo',
      // As far apart as on a phone, also where a mouse is expected.
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      scaffoldBackgroundColor: colors.surfaceContainerLow,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surfaceContainerLow,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: colors.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: roomy,
          shape: rounded,
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: roomy,
          shape: rounded,
          textStyle: label,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
      ),
      pageTransitionsTheme: onDesktop
          ? PageTransitionsTheme(
              builders: {
                for (final p in TargetPlatform.values) p: const _Readable(),
              },
            )
          : null,
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scope(
    crm: widget.crm,
    hub: widget.hub,
    meta: widget.meta,
    replies: widget.replies,
    broadcaster: _broadcaster,
    finder: _finder,
    launcher: widget.launcher,
    desk: _desk,
    guide: widget.guide,
    auto: widget.auto,
    signOut: () async {
      _finder.forget();
      _desk
        ..drafts.clear()
        ..open(null);
      await widget.onSignOut();
    },
    child: MaterialApp(
      navigatorKey: _navigator,
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      locale: Locale(language.value.name),
      supportedLocales: [for (final l in Lang.values) Locale(l.name)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      // The linked pages run behind everything else, out of sight and reach.
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          ListenableBuilder(
            listenable: widget.hub,
            builder: (context, _) => ExcludeSemantics(
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final web in widget.hub.behind)
                        PageHost.current!.behind(web),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: _keys(child!),
          ),
        ],
      ),
      home: widget.gate(const HomePage()),
    ),
  );
}

/// Pages that were drawn for a phone do not stretch over a whole window.
class _Readable extends PageTransitionsBuilder {
  const _Readable();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: animation,
    child: route.isFirst || route.fullscreenDialog
        ? child
        : ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: child,
              ),
            ),
          ),
  );
}
