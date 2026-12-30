import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/meta_hub.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/wa_hub.dart';

import '../test/fake_api.dart';

/// On a real Windows, with nobody signed in and nothing linked.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the whole app shows the code to link WhatsApp with', (t) async {
    await initializeDateFormatting('ar');
    final crm = Crm(FakeApi(), Reminders());
    await crm.saveAccount(null, {
      'name': 'الفرع الرئيسي',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    final hub = WhatsAppHub(crm);
    final meta = MetaHub(crm);
    expect(hub.supported, isTrue);
    await t.pumpWidget(
      App(
        crm: crm,
        hub: hub,
        meta: meta,
        replies: ReplyWatch(crm, hub, meta),
        launcher: Launcher(),
        onSignOut: () async {},
        gate: (home) => home,
      ),
    );
    Future<void> until(Finder what) async {
      for (var i = 0; i < 240 && what.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(what, findsWidgets);
    }

    await until(find.text('واتساب'));
    await t.tap(find.text('واتساب').first);
    await until(find.bySemanticsLabel('كود الربط'));
    debugPrint('code shown: ${hub.sessions.single.status}');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
