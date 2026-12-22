// Runs the app on sample data, without a login:
//   flutter run -d chrome -t test/demo.dart
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/store.dart';

import 'fake_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  final crm = Crm(FakeApi(), Reminders());
  await crm.saveAccount(null, {
    'name': 'كورسات',
    'color': 0xFF2563EB,
    'whatsapp_app': 'personal',
  });
  await crm.saveAccount(null, {
    'name': 'خدمات بوند',
    'color': 0xFFDB2777,
    'whatsapp_app': 'business',
  });
  Future<Contact> add(String name, String phone, int account, String job) =>
      crm.saveContact(null, {
        'name': name,
        'phone': phone,
        'job': job,
        'account_id': crm.accounts[account].id,
        'instagram': 'demo.user',
        'messenger': 'demo.user',
        'tiktok': 'demo.user',
        'source': 'واتساب',
      });
  final a = await add('عميل تجريبي 1', '201000000001', 0, 'مدرس');
  final b = await add('عميل تجريبي 2', '201000000002', 1, 'دكتور أسنان');
  await add('عميل تجريبي 3', '201000000003', 1, 'صاحب مطعم');
  final now = DateTime.now();
  await crm.log(
    a.id,
    ActivityType.call,
    outcome: 'answered',
    body: 'عايز يعرف السعر',
  );
  await crm.saveContact(a.id, {'status': 'qualified'});
  await crm.addFollowUp(
    a.id,
    FollowUpKind.call,
    now.subtract(const Duration(hours: 2)),
    'هيرد في موضوع السعر',
  );
  await crm.addFollowUp(
    b.id,
    FollowUpKind.meeting,
    now.add(const Duration(days: 1)),
    'عرض الخدمات في العيادة',
  );
  runApp(
    App(
      crm: crm,
      launcher: Launcher(),
      onSignOut: () async {},
      gate: (home) => home,
    ),
  );
}
