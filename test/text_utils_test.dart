import 'package:flutter_test/flutter_test.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/text_utils.dart';
import 'package:sales_crm/whatsapp_page.dart';

void main() {
  test('phone numbers become international digits', () {
    const cases = {
      '01012345678': '201012345678',
      '010 1234 5678': '201012345678',
      '٠١٠١٢٣٤٥٦٧٨': '201012345678',
      '1012345678': '201012345678',
      '+20 10 12345678': '201012345678',
      '+20 010 12345678': '201012345678',
      '00201012345678': '201012345678',
      '201012345678': '201012345678',
      '+966 50 123 4567': '966501234567',
      '0223456789': '20223456789',
      'رقمه +20 101 234 5678': '201012345678',
      '123': null,
      'hello': null,
    };
    cases.forEach((input, want) => expect(normalizePhone(input), want));
  });

  test('profile links and user names give the user name', () {
    const cases = {
      '@ahmed.x': 'ahmed.x',
      'ahmed.x': 'ahmed.x',
      'https://www.instagram.com/ahmed.x/?hl=ar': 'ahmed.x',
      'instagram.com/ahmed.x': 'ahmed.x',
      'https://www.tiktok.com/@ahmed.x?lang=ar': 'ahmed.x',
      'https://m.me/ahmed.x': 'ahmed.x',
      'https://www.facebook.com/profile.php?id=1000123': '1000123',
      'احمد علي': null,
      '': null,
    };
    cases.forEach((input, want) => expect(profileHandle(input), want));
  });

  test('WhatsApp link carries the message, spaces as %20', () {
    final c = Contact.fromMap({
      'id': '1',
      'name': 'x',
      'status': 'lead',
      'created_at': '2026-01-01T00:00:00Z',
      'phone': '201012345678',
    });
    expect(
      Channel.whatsapp.uri(c, 'a b&c\nd').toString(),
      'https://wa.me/201012345678?text=a%20b%26c%0Ad',
    );
    expect(Channel.messenger.availableFor(c), isFalse);
  });

  test('open chat is read from the page', () {
    final unsaved = ChatState.parse(
      '{"linked":true,"title":"\u202a+20 10 1234 5678\u202c"}',
    );
    expect(unsaved.phone, '201012345678');
    final saved = ChatState.parse(
      '{"linked":true,"title":"Shop 01012345678","phone":"966501234567"}',
    );
    expect(saved.phone, '966501234567');
    expect(ChatState.parse('{"linked":true,"title":"Mona"}').phone, isNull);
    final linking = ChatState.parse('{"linked":false,"code":"ABCD-1234"}');
    expect((linking.inChat, linking.code), (false, 'ABCD-1234'));
  });
}
