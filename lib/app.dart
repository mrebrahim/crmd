import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'broadcaster.dart';
import 'channels.dart';
import 'finder.dart';
import 'chat_export.dart';
import 'meta_hub.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'ui/brand.dart';
import 'ui/contact_page.dart';
import 'ui/home.dart';
import 'ui/old_chat.dart';
import 'wa_hub.dart';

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
    required this.signOut,
    required super.child,
  }) : super(notifier: crm);

  final WhatsAppHub hub;
  final MetaHub meta;
  final ReplyWatch replies;
  final Broadcaster broadcaster;
  final Finder finder;
  final Launcher launcher;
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
  });

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;
  final ReplyWatch replies;
  final SharedChats? shared;
  final FinderMemory? finds;
  final Launcher launcher;
  final Future<void> Function() onSignOut;

  /// Decides between the login page and the app itself.
  final Widget Function(Widget home) gate;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  final _navigator = GlobalKey<NavigatorState>();
  late final _broadcaster = Broadcaster(widget.crm, widget.hub);
  late final _finder = Finder(
    widget.crm,
    widget.hub,
    widget.meta,
    memory: widget.finds,
  );
  String? _tapped;

  @override
  void initState() {
    super.initState();
    widget.crm.addListener(_openTapped);
    widget.crm.addListener(_openShared);
    widget.shared?.addListener(_openShared);
    widget.crm.reminders.init((contactId) {
      _tapped = contactId;
      _openTapped();
    });
  }

  @override
  void dispose() {
    widget.crm.removeListener(_openTapped);
    widget.crm.removeListener(_openShared);
    widget.shared?.removeListener(_openShared);
    _finder.dispose();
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
      _navigator.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => ContactPage(id: id)),
      );
    });
  }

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
    signOut: () async {
      _finder.forget();
      await widget.onSignOut();
    },
    child: MaterialApp(
      navigatorKey: _navigator,
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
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
                        WebViewWidget(key: ObjectKey(web), controller: web),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: child,
          ),
        ],
      ),
      home: widget.gate(const HomePage()),
    ),
  );
}
