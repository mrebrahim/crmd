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
    _onTap = onTap;
    await opened();
  }

  void Function(String contactId)? _onTap;

  /// Goes to the customer of the notification that opened the app, if one did.
  Future<void> opened() async {
    if (!_supported) return;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      if (launch!.notificationResponse?.payload case final id?) {
        _onTap?.call(id);
      }
    }
  }

  /// Says how an automatic follow-up went.
  Future<void> tell(Contact contact, String title, String body) async {
    if (!_supported) return;
    try {
      await _plugin.show(
        id: Object.hash(contact.id, 'auto') & 0x7fffffff,
        title: title,
        body: body,
        payload: contact.id,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'auto_followups',
            'المتابعة التلقائية',
            channelDescription: 'الرسايل اللي اتبعتت لوحدها',
          ),
        ),
      );
    } catch (e) {
      debugPrint('Reminders: $e');
    }
  }

  static int _replyId(String contactId) =>
      Object.hash(contactId, 'reply') & 0x7fffffff;

  /// A customer wrote back. One notification for each, with the newest.
  Future<void> reply(Contact contact, String title, String body) async {
    if (!_supported) return;
    try {
      await _plugin.show(
        id: _replyId(contact.id),
        title: title,
        body: body,
        payload: contact.id,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'replies',
            'ردود العملاء',
            channelDescription: 'لما عميل بتتابعه يرد عليك',
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.message,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Reminders: $e');
    }
  }

  /// The chat was read, so there is nothing left to tell.
  Future<void> replySeen(String contactId) async {
    if (_supported) await _plugin.cancel(id: _replyId(contactId));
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
        if (f.send == null)
          (at: f.dueAt, f: f, early: false)
        // Gone by then, unless the phone kept the app from sending it.
        else if (f.send == SendState.waiting)
          (at: f.dueAt.add(const Duration(minutes: 10)), f: f, early: false),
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
        title: a.f.send != null
            ? 'رسالة ${contact.name} لسه متبعتتش'
            : '${a.f.kind.verb} ${contact.name}${a.early ? ' كمان نص ساعة' : ''}',
        body: a.f.send != null
            ? 'افتح زبونك وهي هتتبعت لوحدها'
            : a.f.note ?? contact.subtitle,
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
