import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'platform/folders.dart';

enum Lang { ar, en }

/// The language everything is shown in, everywhere at once.
final language = ValueNotifier(Lang.ar);

bool get english => language.value == Lang.en;

/// Both words stand where they are used, so neither can be forgotten.
String tr(String ar, String en) => english ? en : ar;

/// The same for what has to be constant.
class Words {
  const Words(this.ar, this.en);
  final String ar, en;

  String get now => tr(ar, en);
}

/// "1 chat", "2 chats". For the English side of [tr] only.
String many(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

/// Whether Majarra said which language to open in. It then holds for as long as
/// the program runs, and is not for the user to change here.
bool languageFixed = false;

Future<File> get _file async =>
    File('${(await privateFolder()).path}/language.json');

/// Call before anything is shown.
Future<void> loadLanguage(List<String> args) async {
  for (final a in args) {
    if (!a.startsWith('--lang=')) continue;
    if (Lang.values.asNameMap()[a.substring(7)] case final asked?) {
      languageFixed = true;
      language.value = asked;
      return;
    }
  }
  try {
    final file = await _file;
    if (!await file.exists()) return;
    final saved = jsonDecode(await file.readAsString()) as Map;
    language.value = Lang.values.asNameMap()[saved['language']] ?? Lang.ar;
  } catch (e) {
    debugPrint('Language: $e');
  }
}

/// What the user picks, for this device.
Future<void> chooseLanguage(Lang to) async {
  if (languageFixed) return;
  language.value = to;
  try {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'language': to.name}));
  } catch (e) {
    debugPrint('Language: $e');
  }
}

/// Text the program itself saves. It is always saved in Arabic, because it is
/// compared with later and other devices read it, and only shown in English.
const _saved = {
  // Customers without a name.
  'عميل واتساب': 'WhatsApp customer',
  'عميل من ميتا': 'Meta customer',
  // Where a customer came from.
  'واتساب': 'WhatsApp',
  'ماسنجر': 'Messenger',
  'انستجرام': 'Instagram',
  'تيك توك': 'TikTok',
  'فيسبوك': 'Facebook',
  'جوجل': 'Google',
  'زيارة ميدانية': 'Field visit',
  'ترشيح': 'Referral',
  'تاني': 'Other',
  // What the user's business does.
  'عيادات وصحة': 'Clinics and health',
  'تعليم وكورسات': 'Education and courses',
  'عقارات': 'Real estate',
  'مطاعم وكافيهات': 'Restaurants and cafes',
  'ملابس وموضة': 'Clothing and fashion',
  'تجميل وعناية': 'Beauty and care',
  'متجر أونلاين': 'Online store',
  'سيارات': 'Cars',
  'سياحة وسفر': 'Travel and tourism',
  'تشطيب ومقاولات': 'Construction and finishing',
  'تسويق وخدمات': 'Marketing and services',
  'مجال تاني': 'Something else',
  // The history.
  'اتبعتت رسالة': 'Message sent',
  // Why a follow-up did not go out.
  'العميل طلب ميتبعتلوش رسايل': 'The customer asked not to get messages',
  'العميل ملوش رقم واتساب': 'The customer has no WhatsApp number',
  'الرسالة الجاهزة اتمسحت': 'The template was deleted',
  'مش متأكد إنها اتبعتت. بص على الشات الأول':
      'Not sure it was sent. Check the chat first',
  // Why the assistant left a customer to the user.
  'طلب وقف الرسايل': 'Asked to stop messages',
  'مش متأكد من الرد': "Wasn't sure of the answer",
  'الرد فيه رقم مش في معلوماتك':
      "The answer had a number that isn't in your information",
  'الـ AI مردش': "AI didn't respond",
  'مقدرتش أفتح الشات': "Couldn't open the chat",
  'مش متأكد إن الرد اتبعت. بص على الشات الأول':
      'Not sure the reply was sent. Check the chat first',
  // What an exported chat says in place of a file.
  '📎 صورة أو فويس أو ملف': '📎 Picture, voice note or file',
  '📷 صورة': '📷 Picture',
  '🎬 فيديو': '🎬 Video',
  '🎤 فويس': '🎤 Voice note',
  '🎵 صوت': '🎵 Audio',
  '📄 ملف': '📄 File',
  'ستيكر': 'Sticker',
};

/// The same, with something of the user's own after or inside it.
final _savedWith = <(RegExp, String Function(Match))>[
  (
    RegExp('^متابعة تلقائية: (.*)', dotAll: true),
    (m) => 'Automatic follow-up: ${m[1]}',
  ),
  (RegExp('^رد تلقائي: (.*)', dotAll: true), (m) => 'Automatic reply: ${m[1]}'),
  (RegExp(r'^رسالة جماعية · كود (.*)'), (m) => 'Broadcast · code ${m[1]}'),
  (
    RegExp(r'^رسالة جماعية بإيدك · كود (.*)'),
    (m) => 'Broadcast by hand · code ${m[1]}',
  ),
  (
    RegExp(r'^رد عليه (\d+) مرات النهارده\. كمّل إنت$'),
    (m) => 'Replied ${m[1]} times today. Over to you',
  ),
  (RegExp(r'رقم تاني: ([0-9]+)'), (m) => 'Other number: ${m[1]}'),
  (
    RegExp(
      r'^"(.*)" مش على (الكمبيوتر|الموبايل) ده\. ارفعه تاني من الرسايل الجاهزة$',
    ),
    (m) =>
        '"${m[1]}" isn\'t on this ${m[2] == 'الموبايل' ? 'phone' : 'computer'}. Upload it again in Templates',
  ),
];

/// Something saved, in the language of now. Whatever the user wrote is as it is.
String shown(String saved) {
  if (!english) return saved;
  if (_saved[saved] case final word?) return word;
  for (final (form, word) in _savedWith) {
    if (form.hasMatch(saved)) return saved.replaceFirstMapped(form, word);
  }
  return saved;
}
