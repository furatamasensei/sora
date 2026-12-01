import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../../support/fake_server.dart';

/// A session token shaped like the server's (HS256 JWT): only its payload is read here.
String sessionFor(String sub) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': sub, 'email': 'a@b.c', 'exp': 9999999999})}.sig';
}

void main() {
  test('the quota row reads only what the server shows', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {'aktif': true, 'persen': 37, 'reset': '2026-12-31'})));
    final q = await SubscriptionRepository(api, MemSessions()).quota();
    expect((q!.active, q.percent, q.reset), (true, 37, DateTime(2026, 12, 31)));
  });

  test('no reply at all: unknown, not locked', () async {
    final api = apiOn(ScriptedServer((m, p, b) => throw 'offline'));
    expect(await SubscriptionRepository(api, MemSessions()).quota(), isNull);
  });

  test('the account id given to Play is a hash of the account, never the email', () async {
    final repo = SubscriptionRepository(apiOn(ScriptedServer((m, p, b) => (200, {}))), MemSessions(sessionFor('123')));
    expect(await repo.accountId(), 'a665a45920422f9d417e4867efdc4fb8a04a1f3fff1fa07e998e86f7f7a27ae3');
  });

  test('a purchase is sent to the server to check with Google', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'aktif': true, 'persen': 0, 'reset': '2027-01-01'});
    }));
    final q = await SubscriptionRepository(api, MemSessions()).verify('T1', 'sora_bulanan');
    expect(q?.active, true);
    expect(seen, ['POST /subscription {purchase_token: T1, product_id: sora_bulanan}']);
  });
}
