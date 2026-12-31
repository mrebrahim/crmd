import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app.dart';
import '../channels.dart';
import '../chats.dart';
import '../models.dart';
import '../platform/device.dart';
import '../text_utils.dart';
import '../meta_hub.dart';
import '../store.dart';
import '../words.dart';
import 'contact_page.dart';
import 'message_sheet.dart';
import 'result_sheet.dart';

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

String errorText(Object error) => switch (error) {
  LaunchFailure(:final message) || ChatFailure(:final message) => message,
  PostgrestException(:final message) when message.contains('plan_limit') => tr(
    'النسخة المجانية رقم واتساب واحد. اشترك في Unlimited عشان تزود',
    'The free plan has one WhatsApp number. Subscribe to Unlimited '
        'to add more',
  ),
  PostgrestException(:final message) when message.contains('still_renewing') =>
    Crm.stillRenewing,
  PostgrestException(:final message) when message.contains('payments_') => tr(
    'الدفعة اللي فاتت لسه بتتراجع',
    'Your last payment is still being reviewed',
  ),
  PostgrestException(code: '23505') => tr(
    'الرقم ده متسجل قبل كده',
    'This number is already saved',
  ),
  AuthException(:final message) => message,
  _ => tr(
    'محصلش حفظ. اتأكد من النت وجرب تاني',
    'Not saved. Check your internet and try again',
  ),
};

/// Runs [action]; on failure tells the user and returns false.
Future<bool> attempt(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (e) {
    debugPrint('$e');
    if (context.mounted) toast(context, errorText(e));
    return false;
  }
}

Future<bool> confirm(BuildContext context, String question, String yes) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        content: Text(question),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

// `useRootNavigator: false` wherever something opens on top: the tour is the
// app inside the app, and what is saved in it must stay in it.
Future<T?> showSheet<T>(BuildContext context, Widget child) => onDesktop
    ? showDialog<T>(
        context: context,
        useRootNavigator: false,
        builder: (context) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: child,
            ),
          ),
        ),
      )
    : showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: child,
          ),
        ),
      );

Future<DateTime?> pickDateTime(BuildContext context, [DateTime? from]) async {
  final now = DateTime.now();
  final start = from != null && from.isAfter(now)
      ? from
      : now.add(const Duration(hours: 1));
  final day = await showDatePicker(
    context: context,
    useRootNavigator: false,
    initialDate: start,
    firstDate: dayOf(now),
    lastDate: DateTime(now.year + 2),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    useRootNavigator: false,
    initialTime: TimeOfDay.fromDateTime(start),
  );
  if (time == null) return null;
  final picked = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  if (!picked.isAfter(DateTime.now())) {
    if (context.mounted) {
      toast(context, tr('اختار وقت لسه مجاش', 'Choose a time in the future'));
    }
    return null;
  }
  return picked;
}

/// What [callContact] does here.
String get callLabel =>
    onDesktop ? tr('انسخ الرقم', 'Copy number') : tr('اتصل', 'Call');
IconData get callIcon => onDesktop ? Icons.copy : Icons.call;

/// Dials, records the call, and asks how it went for when the user is back.
/// A computer calls nobody: it only hands over the number.
Future<void> callContact(BuildContext context, Contact contact) async {
  if (onDesktop) {
    await Clipboard.setData(ClipboardData(text: '+${contact.phone}'));
    if (context.mounted) {
      toast(
        context,
        tr(
          'الرقم اتنسخ. كلمه من موبايلك وبعدها دوس "قيّم"',
          'Number copied. Call from your phone, then press "Set status"',
        ),
      );
    }
    return;
  }
  final crm = Scope.read(context);
  final launcher = Scope.launcherOf(context);
  if (!await attempt(context, () => launcher.call(contact))) return;
  Activity? activity;
  if (!context.mounted) return;
  // Without a connection the sheet still opens and saves the call itself.
  await attempt(context, () async {
    activity = await crm.log(contact.id, ActivityType.call);
  });
  if (!context.mounted) return;
  await showSheet<void>(
    context,
    ResultSheet(
      contact: crm.contact(contact.id) ?? contact,
      kind: FollowUpKind.call,
      activity: activity,
    ),
  );
}

Future<void> messageContact(
  BuildContext context,
  Contact contact, [
  Channel? channel,
]) {
  final link = chatsWith(
    Scope.hubOf(context),
    Scope.metaOf(context),
    contact,
  ).firstOrNull;
  // A linked line has the chat right here, on the customer's page.
  if (channel == null &&
      link?.chat != null &&
      link!.session.status == LinkStatus.ready) {
    openContact(context, contact.id);
    return Future.value();
  }
  return showSheet<void>(
    context,
    MessageSheet(contact: contact, initial: channel),
  );
}

void openContact(BuildContext context, String id) {
  if (onDesktop) {
    final desk = Scope.deskOf(context);
    Navigator.popUntil(context, (r) => r.isFirst);
    return desk.open(id);
  }
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ContactPage(id: id)),
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final Status status;

  @override
  Widget build(BuildContext context) => _Pill(status.label, status.color);
}

/// Which app the customer writes on, and for a Page, which Page.
class ChannelBadge extends StatelessWidget {
  const ChannelBadge(this.channel, {super.key, this.page});
  final Channel channel;
  final String? page;

  @override
  Widget build(BuildContext context) =>
      _Pill([channel.type.label, ?page].join(' · '), channel.color);

  static List<Widget> of(BuildContext context, Contact c) {
    final pages = Scope.watch(context).metaPages;
    final page = pages.where((p) => p.id == c.metaPage).firstOrNull?.name;
    return [
      for (final ch in Channel.of(c))
        ChannelBadge(ch, page: ch == Channel.whatsapp ? null : page),
    ];
  }
}

class AccountBadge extends StatelessWidget {
  const AccountBadge(this.account, {super.key});
  final Account account;

  @override
  Widget build(BuildContext context) => _Pill(account.name, account.color);
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? .3 : .12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: dark ? Color.lerp(color, Colors.white, .6) : color,
        ),
      ),
    );
  }
}

class StatusPicker extends StatelessWidget {
  const StatusPicker({super.key, required this.value, required this.onChanged});
  final Status value;
  final ValueChanged<Status> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final s in Status.ratings)
        ChoiceChip(
          label: Text(s.label),
          selected: s == value,
          showCheckmark: false,
          selectedColor: s.color,
          labelStyle: s == value ? const TextStyle(color: Colors.white) : null,
          onSelected: (_) => onChanged(s),
        ),
    ],
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700, color: color),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.text, {super.key, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 32),
    child: Column(
      children: [
        Icon(icon, size: 44, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        Text(text, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ],
    ),
  );
}

/// Goes to the other language, called by its own name.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => chooseLanguage(english ? Lang.ar : Lang.en),
    icon: const Icon(Icons.language),
    label: Text(tr('English', 'العربية')),
  );
}
