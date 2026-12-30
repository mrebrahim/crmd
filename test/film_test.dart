import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/desk.dart';
import 'package:sales_crm/sample.dart';

/// Photographs the program on its made-up customers, for the short film that
/// explains it: `FILM=<folder> flutter test test/film_test.dart`.
final _film = Platform.environment['FILM'];

void main() {
  setUpAll(() async {
    if (_film == null) return;
    await initializeDateFormatting('ar');
    final root = File(Platform.resolvedExecutable).parent.path.split('/bin/');
    Future<ByteData> bytes(String path) async =>
        ByteData.sublistView(File(path).readAsBytesSync());
    final cairo = FontLoader('Cairo');
    for (final f in ['400Regular', '600SemiBold', '700Bold']) {
      cairo.addFont(bytes('assets/fonts/Cairo_$f.ttf'));
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        bytes(
          '${root.first}/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf',
        ),
      );
    await cairo.load();
    await icons.load();
  });

  testWidgets('photographs for the film', skip: _film == null, (t) async {
    // Shadows are drawn as thick lines in tests.
    debugDisableShadows = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
    const size = Size(1366, 768);
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sample = (await t.runAsync(Sample.make))!;
    final desk = Desk(touring: true);
    final frame = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: App(
          crm: sample.crm,
          hub: sample.hub,
          meta: sample.meta,
          replies: sample.replies,
          launcher: SampleLauncher(),
          desk: desk,
          onSignOut: () async {},
          gate: (home) => home,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.runAsync(
      () => precacheImage(
        const AssetImage('assets/brand/mark.png'),
        t.element(find.byType(Scaffold).first),
      ),
    );
    await t.pumpAndSettle();

    final shots = <Map<String, Object>>[];
    // What is pressed next goes with the picture it is pressed on.
    Future<void> shot(String name, [Finder? press]) async {
      final box =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await box.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_film/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
      final at = press == null ? null : t.getCenter(press);
      shots.add({
        'name': name,
        if (at != null) 'x': at.dx / size.width,
        if (at != null) 'y': at.dy / size.height,
      });
      if (press == null) return;
      await t.tap(press);
      await t.pumpAndSettle();
    }

    await shot('today', find.text('العملاء').first);
    await shot('list', find.text('منى').first);
    await shot('chat', find.widgetWithText(ChoiceChip, 'Lead').last);
    await shot('rated', find.text('حدد معاد').last);
    await shot('when', find.text('بكرة').last);
    await shot('planned', find.text('حفظ').last);
    await shot('saved');
    desk.go(3);
    await t.pumpAndSettle();
    await shot('templates');
    desk.go(4);
    await t.pumpAndSettle();
    await shot('many');
    File('$_film/shots.json').writeAsStringSync(jsonEncode(shots));
    await t.pumpWidget(const SizedBox());
    sample.dispose();
    debugDisableShadows = true;
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
