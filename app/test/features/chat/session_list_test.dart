import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/view/session_list.dart';

void main() {
  test('conversations are grouped by how long ago they were active', () {
    final now = DateTime(2026, 11, 30, 9);
    int at(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
    expect(groupOf(at(DateTime(2026, 11, 30, 0, 5)), now), 'Hari ini');
    expect(groupOf(at(DateTime(2026, 11, 29, 23, 59)), now), 'Kemarin', reason: 'by calendar day, not 24 hours');
    expect(groupOf(at(DateTime(2026, 11, 25)), now), '7 hari terakhir');
    expect(groupOf(at(DateTime(2026, 11, 10)), now), '30 hari terakhir');
    expect(groupOf(at(DateTime(2026, 9, 1)), now), 'Lebih lama');
  });
}
