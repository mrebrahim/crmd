import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';

void main() {
  test('schedules future follow-ups, meetings with an early alert', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            calls.add(call);
            return null;
          },
        );

    final contact = Contact.fromMap({
      'id': 'c1',
      'name': 'أحمد',
      'status': 'lead',
      'created_at': '2026-01-01T00:00:00Z',
    });
    FollowUp followUp(String id, String kind, Duration fromNow) =>
        FollowUp.fromMap({
          'id': id,
          'contact_id': 'c1',
          'kind': kind,
          'due_at': DateTime.now().add(fromNow).toUtc().toIso8601String(),
          'note': null,
        });

    await Reminders().sync(
      [
        followUp('past', 'call', const Duration(hours: -1)),
        followUp('call', 'call', const Duration(hours: 1)),
        followUp('meet', 'meeting', const Duration(hours: 2)),
      ],
      {'c1': contact},
    );

    expect(calls.first.method, 'cancelAllPendingNotifications');
    final scheduled = calls
        .where((c) => c.method == 'zonedSchedule')
        .map((c) => c.arguments as Map)
        .toList();
    expect(scheduled.map((a) => a['title']), [
      'اتصل بـ أحمد',
      'ميتنج مع أحمد كمان نص ساعة',
      'ميتنج مع أحمد',
    ]);
    expect(scheduled.map((a) => a['id']).toSet(), hasLength(3));
    expect(scheduled.every((a) => a['payload'] == 'c1'), isTrue);
    expect(scheduled.first['timeZoneName'], 'Etc/UTC');
  });
}
