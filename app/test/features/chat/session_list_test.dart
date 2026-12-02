import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/chat/view/session_list.dart';
import 'package:sora/l10n/app_localizations.dart';

void main() {
  late AppLocalizations id;
  setUpAll(() async => id = await AppLocalizations.delegate.load(const Locale('id')));

  test('conversations are grouped by how long ago they were active', () {
    final now = DateTime(2026, 11, 30, 9);
    int at(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
    expect(groupOf(at(DateTime(2026, 11, 30, 0, 5)), now, id), 'Hari ini');
    expect(groupOf(at(DateTime(2026, 11, 29, 23, 59)), now, id), 'Kemarin', reason: 'by calendar day, not 24 hours');
    expect(groupOf(at(DateTime(2026, 11, 25)), now, id), '7 hari terakhir');
    expect(groupOf(at(DateTime(2026, 11, 10)), now, id), '30 hari terakhir');
    expect(groupOf(at(DateTime(2026, 9, 1)), now, id), 'Lebih lama');
  });
}
