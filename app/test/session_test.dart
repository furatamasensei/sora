import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/session.dart';

String _token(DateTime exp) {
  String part(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': '1', 'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

void main() {
  final now = DateTime(2026, 11, 19);
  test('a session is fresh until a day before it runs out', () {
    expect(sessionExpired(_token(now.add(const Duration(days: 29))), now: now), isFalse);
    expect(sessionExpired(_token(now.add(const Duration(hours: 12))), now: now), isTrue);
    expect(sessionExpired(_token(now.subtract(const Duration(days: 1))), now: now), isTrue);
  });

  test('a token that cannot be read counts as expired', () {
    expect(sessionExpired('garbage'), isTrue);
    expect(sessionExpired('a.b.c'), isTrue);
  });

  test('the session is every provider key', () {
    expect(sessionEnv('t').split('\n'), ['OPENROUTER_API_KEY=t', 'GROQ_API_KEY=t', 'OPENCODE_API_KEY=t', 'TAVILY_API_KEY=t']);
  });
}
