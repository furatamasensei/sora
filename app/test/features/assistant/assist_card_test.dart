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

  testWidgets('renders markdown and hides raw openui blocks', (t) async {
    await t.pumpWidget(
      AssistCardApp(
        onClose: () {},
        onType: (_) {},
        initial: const {
          'state': 'speaking',
          'heard': 'ada rekomendasi?',
          'reply': 'Ada **Jumikar** dan SAMJO.\n\n```openui\nroot = Carousel([p1])\n```',
          'note': '',
        },
        locale: const Locale('id'),
      ),
    );
    await t.pump();
    expect(find.textContaining('Jumikar', findRichText: true), findsOneWidget);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('root = Carousel', findRichText: true), findsNothing);
  });
}
