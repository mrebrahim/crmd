import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// Phone notifications for the follow-ups. They are scheduled on the device,
/// so they fire on time without a connection.
class Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void> _queue = Future.value();

  /// Android allows an app 500 pending alarms; the rest are scheduled as
  /// earlier ones pass, on the next sync.
  static const _max = 200;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// [onTap] receives the contact id, also when the tap launched the app.
  Future<void> init(void Function(String contactId) onTap) async {
    if (!_supported) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload case final id?) onTap(id);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      if (launch!.notificationResponse?.payload case final id?) onTap(id);
    }
  }

  Future<void> askPermission() async {
    if (!_supported) return;
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  /// Replaces everything scheduled with the given follow-ups.
  Future<void> sync(List<FollowUp> followUps, Map<String, Contact> contacts) {
    if (!_supported) return Future.value();
    return _queue = _queue
        .then((_) => _sync(followUps, contacts))
        .catchError((Object e) => debugPrint('Reminders: $e'));
  }

  Future<void> _sync(
    List<FollowUp> followUps,
    Map<String, Contact> contacts,
  ) async {
    await _plugin.cancelAllPendingNotifications();
    final now = DateTime.now();
    final alerts = <({DateTime at, FollowUp f, bool early})>[
      for (final f in followUps) ...[
        (at: f.dueAt, f: f, early: false),
        // Meetings and visits need time to get there.
        if (f.kind == FollowUpKind.meeting || f.kind == FollowUpKind.visit)
          (
            at: f.dueAt.subtract(const Duration(minutes: 30)),
            f: f,
            early: true,
          ),
      ],
    ]..removeWhere((a) => !a.at.isAfter(now));
    alerts.sort((a, b) => a.at.compareTo(b.at));

    for (final a in alerts.take(_max)) {
      final contact = contacts[a.f.contactId];
      if (contact == null) continue;
      await _plugin.zonedSchedule(
        id: Object.hash(a.f.id, a.early) & 0x7fffffff,
        scheduledDate: tz.TZDateTime.from(a.at, tz.UTC),
        title:
            '${a.f.kind.verb} ${contact.name}${a.early ? ' كمان نص ساعة' : ''}',
        body: a.f.note ?? contact.subtitle,
        payload: contact.id,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'followups',
            'مواعيد المتابعة',
            channelDescription: 'تذكير بالمكالمات والزيارات والميتنجات',
            importance: Importance.max,
            priority: Priority.high,
          ),
        ),
      );
    }
  }
}
