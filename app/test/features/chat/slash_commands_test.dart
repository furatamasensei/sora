import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/view/slash_commands.dart';

void main() {
  test('typing after "/" narrows the list; phone-only commands stay off the desktop', () {
    expect(matchingCommands('ca', phone: true).map((c) => c.name), ['catat', 'catatan', 'cari']);
    expect(matchingCommands('', phone: true), hasLength(slashCommands.length));
    expect(matchingCommands('te', phone: false).map((c) => c.name), ['tempat'], reason: 'no /telepon on a computer');
    expect(matchingCommands('BA', phone: false).single.app, isTrue, reason: '/baru is the app\'s own');
    expect(matchingCommands('zz', phone: true), isEmpty);
  });
}
