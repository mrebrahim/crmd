import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sales_crm/trial.dart';

void main() {
  testWidgets('the trial links, then shows chats and opens one', (
    tester,
  ) async {
    await initializeDateFormatting('ar');
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo_400Regular.ttf'));
    await font.load();

    final work = TrialWork();
    final s = work.session;
    s.addListener(work.notifyListeners);
    await tester.pumpWidget(Trial(work: work));
    expect(find.text('بفتح الواتساب...'), findsOneWidget);

    s.receive('{"linked": false}');
    await tester.pump();
    expect(find.text('اربط الواتساب'), findsOneWidget);

    s
      ..receive('{"linked": true}')
      ..receive('{"type": "ready"}')
      ..receive(
        '{"type": "chats", "chats": ['
        '{"id": "1@c.us", "name": "عميل تجربة", "t": 1767000000, '
        '"last": {"kind": "chat", "text": "السعر كام؟"}}]}',
      )
      ..receive(
        '{"type": "messages", "chat": "1@c.us", "messages": ['
        '{"id": "a", "kind": "chat", "text": "السلام عليكم", "t": 1766999900},'
        '{"id": "b", "kind": "chat", "text": "أهلا بيك", "fromMe": true, "t": 1766999950}]}',
      );
    await tester.pump();
    await tester.tap(find.text('عميل تجربة'));
    await tester.pump();
    expect(find.text('أهلا بيك'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
