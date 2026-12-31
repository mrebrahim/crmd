import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'words.dart';

/// The ways to write to a customer. None of these apps lets another app press
/// "send", so each one opens on the customer's chat with the text ready.
enum Channel {
  whatsapp(ActivityType.whatsapp, 'phone', Color(0xFF25A15A)),
  messenger(ActivityType.messenger, 'messenger', Color(0xFF0A7CFF)),
  instagram(ActivityType.instagram, 'instagram', Color(0xFFD62976)),
  tiktok(ActivityType.tiktok, 'tiktok', Color(0xFF111111));

  const Channel(this.type, this.field, this.color);
  final ActivityType type;

  /// The contact field that makes this channel reachable.
  final String field;
  final Color color;

  /// The linked lines this customer writes on.
  static List<Channel> of(Contact c) => [
    if (c.waId != null) whatsapp,
    if (c.metaId case final id?)
      id.startsWith('instagram:') ? instagram : messenger,
  ];

  bool availableFor(Contact c) => c.text(field) != null;

  /// WhatsApp takes the text in the link; the others need a paste.
  bool get needsPaste => this != whatsapp;

  Uri uri(Contact c, String text) {
    final to = Uri.encodeComponent(c.text(field)!);
    return Uri.parse(switch (this) {
      whatsapp =>
        'https://wa.me/$to${text.isEmpty ? '' : '?text=${Uri.encodeComponent(text)}'}',
      messenger => 'https://m.me/$to',
      instagram => 'https://ig.me/m/$to',
      tiktok => 'https://www.tiktok.com/@$to',
    });
  }
}

class LaunchFailure implements Exception {
  const LaunchFailure(this.message);
  final String message;
}

class Launcher {
  Future<void> open(Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw LaunchFailure(
        tr('مفيش برنامج يفتح ده هنا', "There's no app here that can open this"),
      );
    }
  }

  static const _native = MethodChannel('sales_crm/native');

  /// Rings right away; opens the dialer if the user refused the permission.
  Future<void> call(Contact c) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return open(Uri(scheme: 'tel', path: '+${c.phone}'));
    }
    final ok = await _native.invokeMethod<bool>('call', {
      'number': '+${c.phone}',
    });
    if (ok != true) {
      throw LaunchFailure(tr('مقدرتش أفتح الاتصال', "Couldn't start the call"));
    }
  }

  Future<void> message(
    Contact c,
    Channel channel,
    String text,
    WhatsAppApp app,
  ) async {
    final uri = channel.uri(c, text);
    if (channel.needsPaste && text.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: text));
    }
    if (channel == Channel.whatsapp &&
        app != WhatsAppApp.any &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      final intent = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: uri.toString(),
        package: app == WhatsAppApp.business
            ? 'com.whatsapp.w4b'
            : 'com.whatsapp',
      );
      if (await intent.canResolveActivity() != true) {
        throw LaunchFailure(
          tr(
            '${app.label} مش متسطب على الموبايل',
            "${app.label} isn't installed on this phone",
          ),
        );
      }
      return intent.launch();
    }
    await open(uri);
  }
}
