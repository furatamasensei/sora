import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/chat/view/reply_text.dart';
import 'package:sora/features/chat/view/widgets/events_card.dart';
import 'package:sora/features/chat/view/widgets/link_chip.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id'));

  test('a pasted link becomes a chip; the sentence around it stays text', () {
    final span = linkedText('catat ini https://docs.google.com/spreadsheets/d/abc/edit. ya', null, (_) async => null);
    final parts = span.children!;
    expect((parts[0] as TextSpan).text, 'catat ini ');
    final chip = (parts[1] as WidgetSpan).child as LinkChip;
    expect(chip.url.toString(), 'https://docs.google.com/spreadsheets/d/abc/edit');
    expect(googleApp(chip.url), 'sheets');
    expect((parts[2] as TextSpan).text, '. ya');
    expect(linkedText('tanpa link', null, (_) async => null).children, isNull);
    expect(googleApp(Uri.parse('https://example.com/a')), isNull);
  });

  test('an events block is split out and read in order', () {
    final r = splitReply('Sudah dicatat.\n\n```events\n{"events":[{"title":"Work","start":"2026-12-14T15:30","end":"2026-12-14T17:00","all_day":false}]}\n```');
    expect(r.text, 'Sudah dicatat.');
    expect(parseEvents(r.events!).single['title'], 'Work');
    expect(parseEvents('not json'), isEmpty);
  });

  test('an event reads as day, date and times', () {
    expect(eventWhen({'start': '2026-12-14T15:30', 'end': '2026-12-14T17:00', 'all_day': false}, 'id'), 'Sen, 14 Des 2026, 15.30 – 17.00');
    expect(
      eventWhen({'start': '2026-12-14T22:00', 'end': '2026-12-15T00:00', 'all_day': false}, 'id'),
      'Sen, 14 Des 2026, 22.00 – Sel, 15 Des 2026, 00.00',
    );
    expect(eventWhen({'start': '2026-12-14', 'end': '2026-12-15', 'all_day': true}, 'id'), 'Sen, 14 Des 2026');
  });
}
