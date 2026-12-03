import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/chat/view/reply_text.dart';

void main() {
  Future<void> show(WidgetTester t, String text) => t.pumpWidget(
    MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(body: ReplyText(text)),
    ),
  );

  testWidgets('markdown shows as rich text: bold, list items, no raw marks', (t) async {
    await show(t, 'Sudah aku catat:\n\n- **Rp18.000** kopi\n- roti\n\nPakai `keuangan`.');
    final all = find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join('\n');
    expect(all, contains('Sudah aku catat:'));
    expect(all, contains('Rp18.000 kopi'));
    expect(all, contains('roti'));
    expect(all, contains('Pakai keuangan.'));
    expect(all, isNot(contains('**')));
    expect(all, isNot(contains('`')));
  });

  testWidgets('a growing reply re-parses when its text changes', (t) async {
    await show(t, 'Pelangi');
    await show(t, 'Pelangi **muncul**');
    final all = find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join();
    expect(all, contains('Pelangi muncul'));
  });

  test('plan and file blocks are told apart from the prose; an unclosed one is still streaming', () {
    final reply = splitReply('Sudah selesai.\n```plan\n{"id":"p1"}\n```\n```file\n{"id":"f1"}\n```');
    expect(reply.text, 'Sudah selesai.');
    expect(reply.ui, isNull);
    expect(reply.plan, '\n{"id":"p1"}\n');
    expect(reply.file, '\n{"id":"f1"}\n');

    final streaming = splitReply('Tunggu\n```plan\n{"id":"p');
    expect(streaming.text, 'Tunggu');
    expect(streaming.plan, isNull, reason: 'drawn only once its closing fence arrives');
  });
}
