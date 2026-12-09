import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/card/assist_card.dart';
import 'package:sora/ui/voice/voice_ring.dart';

void main() {
  test('the card orb follows the card state', () {
    expect(cardRing('listening'), VoiceRingState.listening);
    expect(cardRing('thinking'), VoiceRingState.processing);
    expect(cardRing('speaking'), VoiceRingState.speaking);
    expect(cardRing('anything else'), VoiceRingState.listening);
  });

  testWidgets('shows status, what Sora heard and her reply; a tap above the card closes it', (t) async {
    var closed = 0;
    await t.pumpWidget(
      AssistCardApp(
        onClose: () => closed++,
        onType: (_) {},
        initial: const {'state': 'speaking', 'heard': 'ini apa?', 'reply': 'Itu bebek.', 'note': ''},
        locale: const Locale('id'),
      ),
    );
    await t.pump();
    expect(find.text('Sora'), findsOneWidget);
    expect(find.text('ini apa?'), findsOneWidget);
    expect(find.text('Itu bebek.'), findsOneWidget);
    await t.tapAt(const Offset(200, 50));
    await t.pump(const Duration(milliseconds: 100));
    expect(closed, 0, reason: 'the close plays first');
    await t.pump(const Duration(milliseconds: 300));
    expect(closed, 1, reason: 'then the session ends');
    await t.tap(find.byTooltip('Tutup'));
    await t.pump(const Duration(milliseconds: 400));
    expect(closed, 2);
  });

  testWidgets('typing instead of talking: the keyboard button opens a field, send passes the text on', (t) async {
    final sent = <String>[];
    await t.pumpWidget(AssistCardApp(onClose: () {}, onType: sent.add, locale: const Locale('id')));
    await t.pump();
    expect(find.byType(EditableText), findsNothing);
    await t.tap(find.byTooltip('Ketik'));
    await t.pump();
    await t.enterText(find.byType(EditableText), '  catat beli kopi 18 ribu ');
    await t.tap(find.byTooltip('Kirim'));
    await t.pump();
    expect(sent, ['catat beli kopi 18 ribu']);
    expect(find.text('catat beli kopi 18 ribu'), findsNothing, reason: 'the field is cleared after sending');
    await t.tap(find.byTooltip('Kirim'));
    expect(sent, hasLength(1), reason: 'an empty field sends nothing');
  });

  testWidgets('renders markdown and openui blocks and forwards actions', (t) async {
    final sent = <String>[];
    final urls = <String>[];
    await t.pumpWidget(
      AssistCardApp(
        onClose: () {},
        onType: sent.add,
        onOpenUrl: urls.add,
        initial: const {
          'state': 'speaking',
          'heard': 'ada rekomendasi?',
          'reply':
              'Ada **Jumikar** dan SAMJO.\n\n'
              '```openui\n'
              'root = Stack([p1, c1])\n'
              'p1 = Place("Jumikar Nganjuk", "Jl. Ahmad Yani", "★ 4,9", null, "https://maps.google.com/?cid=1")\n'
              'c1 = Chips(["Cari lagi"])\n'
              '```',
          'note': '',
        },
        locale: const Locale('id'),
      ),
    );
    await t.pump();
    expect(find.textContaining('Jumikar', findRichText: true), findsWidgets);
    expect(find.text('Jumikar Nganjuk'), findsOneWidget);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('root = Stack', findRichText: true), findsNothing);
    await t.ensureVisible(find.text('Cari lagi'));
    await t.tap(find.text('Cari lagi'));
    await t.pump();
    expect(sent, ['Cari lagi']);
    await t.ensureVisible(find.text('Buka di Maps'));
    await t.tap(find.text('Buka di Maps'));
    await t.pump();
    expect(urls, ['https://maps.google.com/?cid=1']);
  });

  testWidgets('auto-scrolls long streaming replies to the bottom', (t) async {
    const ch = MethodChannel('test/assist_card_scroll');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(ch, null));

    await t.pumpWidget(
      AssistCardApp(onClose: () {}, onType: (_) {}, channel: ch, locale: const Locale('id')),
    );
    await t.pump();

    final long1 = List.generate(40, (i) => 'Baris ke-${i + 1} dari balasan Sora yang panjang.').join('\n\n');
    await messenger.handlePlatformMessage(
      ch.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('view', {'state': 'speaking', 'heard': 'tes', 'reply': long1, 'note': ''}),
      ),
      (_) {},
    );
    await t.pump();
    await t.pump();

    final ctrl = t.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;
    expect(ctrl.position.maxScrollExtent, greaterThan(0));
    expect(ctrl.offset, ctrl.position.maxScrollExtent);

    final long2 = '$long1\n\n${List.generate(15, (i) => 'Tambahan baris ke-${i + 41}.').join('\n\n')}';
    await messenger.handlePlatformMessage(
      ch.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('view', {'state': 'speaking', 'heard': 'tes', 'reply': long2, 'note': ''}),
      ),
      (_) {},
    );
    await t.pump();
    await t.pump();

    expect(ctrl.offset, ctrl.position.maxScrollExtent);
  });

  testWidgets('live camera button triggers onCamera', (t) async {
    var opened = 0;
    await t.pumpWidget(
      AssistCardApp(
        onClose: () {},
        onType: (_) {},
        onCamera: () => opened++,
        locale: const Locale('id'),
      ),
    );
    await t.pump();
    await t.tap(find.byTooltip('Kamera Live'));
    await t.pump();
    expect(opened, 1);
  });
}
