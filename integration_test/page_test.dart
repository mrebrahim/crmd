import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/chats.dart';
import 'package:sales_crm/platform/page_host.dart';
import 'package:sales_crm/wa_hub.dart';
import 'package:sales_crm/wa_page.dart';

/// Needs the internet and a real web view. Links nothing: it goes as far as
/// WhatsApp's linking code, and asks the bridge whether it is there.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the real page shows its code and the bridge answers', (
    tester,
  ) async {
    final session = WaSession('test');
    final made = ValueNotifier(0);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: made,
          builder: (context, _, _) => Stack(
            children: [
              if (session.web case final web?) PageHost.current!.behind(web),
              const Positioned.fill(child: ColoredBox(color: Colors.white)),
            ],
          ),
        ),
      ),
    );
    await openPage(session, PageHost.current!, onMade: () => made.value++);

    Future<void> until(bool Function() done, String what) async {
      for (var i = 0; i < 240 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(done(), isTrue, reason: '$what: ${session.status}');
    }

    await until(() => session.page.qr != null, 'the code');
    expect(session.status, LinkStatus.needsLink);

    // The app itself injects this only once the account is linked.
    final web = session.web!;
    await web.runJavaScript('window.WPPConfig = {sendStatusToDevice: false};');
    await web.runJavaScript(
      lighter(
        await DefaultAssetBundle.of(tester.element(find.byType(Stack).first))
            .loadString('assets/whatsapp/wa-js-4.8.6.js'),
      ),
    );
    await web.runJavaScript(
      await DefaultAssetBundle.of(tester.element(find.byType(Stack).first))
          .loadString('assets/whatsapp/bridge.js'),
    );
    final answered = await tester.runAsync(session.alive);
    expect(answered, isTrue);

    // Nobody sees the page, and it still keeps time.
    final ticks = await tester.runAsync(() async {
      await web.runJavaScript(
        'window.__ticks = 0; setInterval(() => window.__ticks++, 100);',
      );
      await Future<void>.delayed(const Duration(seconds: 5));
      return await web.runJavaScriptReturningResult('window.__ticks');
    });
    debugPrint('ticks: $ticks');
    expect(num.parse('$ticks'), greaterThan(30));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
