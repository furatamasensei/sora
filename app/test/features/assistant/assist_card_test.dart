import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/assistant/card/assist_card.dart';
import 'package:yui_companion/ui/voice/voice_ring.dart';

void main() {
  test('the card orb follows the card state', () {
    expect(cardRing('listening'), VoiceRingState.listening);
    expect(cardRing('thinking'), VoiceRingState.processing);
    expect(cardRing('speaking'), VoiceRingState.speaking);
    expect(cardRing('anything else'), VoiceRingState.listening);
  });

  testWidgets('shows status, what Sora heard and her reply; a tap above the card closes it', (t) async {
    var closed = 0;
    await t.pumpWidget(AssistCardApp(onClose: () => closed++, initial: const {'state': 'speaking', 'heard': 'ini apa?', 'reply': 'Itu bebek.', 'note': ''}));
    await t.pump();
    expect(find.text('Sora'), findsOneWidget);
    expect(find.text('ini apa?'), findsOneWidget);
    expect(find.text('Itu bebek.'), findsOneWidget);
    await t.tapAt(const Offset(200, 50));
    expect(closed, 1);
    await t.tap(find.byTooltip('Tutup'));
    expect(closed, 2);
  });
}
