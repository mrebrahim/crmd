import 'package:flutter_test/flutter_test.dart';
import 'package:sales_crm/chat_export.dart';

ChatExport? read(String text, [String name = 'WhatsApp Chat with Mona.txt']) =>
    ChatExport.read((name: name, text: text));

void main() {
  test('an English export', () {
    final chat = read(
      '12/23/26, 9:41\u202fPM - Messages and calls are end-to-end encrypted.\n'
      '12/23/26, 9:41\u202fPM - Mona: How much?\r\nand when: today?\n'
      '12/23/26, 12:05\u202fAM - Bond: <Media omitted>\n'
      '12/24/26, 12:10\u202fPM - Bond: IMG-20261224-WA0001.jpg (file attached)\n',
    )!;
    expect(chat.title, 'Mona');
    expect(chat.customer, 'Mona');
    expect(chat.isGroup, isFalse);
    expect(chat.lines.map((l) => (l.sender, l.time, l.text)), [
      ('Mona', DateTime(2026, 12, 23, 21, 41), 'How much?\nand when: today?'),
      ('Bond', DateTime(2026, 12, 23, 0, 5), '📎 صورة أو فويس أو ملف'),
      ('Bond', DateTime(2026, 12, 24, 12, 10), '📷 صورة'),
    ]);
    expect(chat.messages('Mona').map((m) => m['fromMe']), [false, true, true]);
  });

  test('an Arabic export keeps the text as written', () {
    final chat = read(
      '\u200f٥\u200f/١٢\u200f/٢٠٢٦، ٩:٠٥ م - منى: عايزة ٣ كورسات\n'
          '\u200f٦\u200f/١٢\u200f/٢٠٢٦، ١٢:٠٥ ص - بوند: \u200f<تم استبعاد الوسائط>\n',
      'محادثة واتساب مع منى.txt',
    )!;
    expect(chat.customer, 'منى');
    expect(chat.lines.map((l) => (l.time, l.text)), [
      (DateTime(2026, 12, 5, 21, 5), 'عايزة ٣ كورسات'),
      (DateTime(2026, 12, 6, 0, 5), '📎 صورة أو فويس أو ملف'),
    ]);
  });

  test('an iPhone export, a name with a colon, an unsaved number', () {
    final chat = read(
      '[24/01/2026, 13:46:00] Dr: Ali: hi\n[24/01/2026, 13:47:00] Me: yes\n',
      'WhatsApp Chat - Dr: Ali.zip',
    )!;
    expect(chat.senders, ['Dr: Ali', 'Me']);
    expect(chat.lines.first.time, DateTime(2026, 1, 24, 13, 46));
    expect(
      read('1/2/26, 10:00 - +20 10 1234: a\n')!.senders.single,
      '+20 10 1234',
    );
  });

  test('dates that could be either are read in the order that fits', () {
    final chat = read(
      '1/12/26, 10:00 - A: a\n2/3/26, 10:00 - A: b\n3/1/26, 10:00 - A: c\n',
    )!;
    expect(chat.lines.map((l) => l.time.month), [1, 2, 3]);
  });

  test('groups and other texts are told apart', () {
    expect(read('hello\nthere: you'), isNull);
    expect(read(''), isNull);
    final lines = [
      for (var i = 0; i < 12; i++) '1/2/26, 10:0${i % 10} - ${'ABC'[i % 3]}: x',
    ];
    expect(read(lines.join('\n'))!.isGroup, isTrue);
  });
}
