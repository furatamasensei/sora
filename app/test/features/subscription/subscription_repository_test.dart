import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../../support/fake_server.dart';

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

  test('the account id given to Play is the one the server sent with the opaque session', () async {
    final sessions = MemSessions('eyJpdiI6IkFBQSJ9', 'a665a45920422f9d417e4867efdc4fb8a04a1f3fff1fa07e998e86f7f7a27ae3');
    final repo = SubscriptionRepository(apiOn(ScriptedServer((m, p, b) => (200, {}))), sessions);
    expect(await repo.accountId(), 'a665a45920422f9d417e4867efdc4fb8a04a1f3fff1fa07e998e86f7f7a27ae3');
  });

  test('the payment options carry both prices and the credit packs', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'aktif': true,
      'sumber': 'xendit',
      'xendit': {'tersedia': true, 'harga_idr': 165000},
      'dodo': {'tersedia': false, 'harga_usd': 10},
      'kredit': [
        {'idr': 25000, 'usd': 1.5},
      ],
    })));
    final o = await SubscriptionRepository(api, MemSessions()).payments();
    expect((o!.active, o.source), (true, 'xendit'));
    expect((o.xendit.available, o.xendit.priceIdr, o.dodo.available), (true, 165000, false));
    expect(o.packs.single.idr, 25000);
    expect(o.defaultProvider('id'), 'xendit');
  });

  test('a subscription checkout posts the provider and returns the hosted url', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'url': 'https://dodo.test/x'});
    }));
    final c = await SubscriptionRepository(api, MemSessions()).checkoutSubscription('dodo');
    expect(c.url, 'https://dodo.test/x');
    expect(seen, ['POST /payments/checkout {provider: dodo, jenis: langganan}']);
  });

  test('a credit order returns its QR and id', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {'id': 'o1', 'qr': '000201', 'kedaluwarsa': 1799999999, 'usd': 1.5})));
    final c = await SubscriptionRepository(api, MemSessions()).buyCredits(25000);
    expect((c.id, c.qr, c.usd), ('o1', '000201', 1.5));
    expect(c.expires, DateTime.fromMillisecondsSinceEpoch(1799999999 * 1000));
  });

  test('cancelling surfaces the server refusal', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (409, {'code': 'no_external_subscription'})));
    expect(
      () => SubscriptionRepository(api, MemSessions()).cancel(),
      throwsA(isA<SubscriptionError>()),
    );
  });

  test('a purchase is sent to the server to check with Google', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'aktif': true, 'persen': 0, 'reset': '2027-01-01'});
    }));
    final q = await SubscriptionRepository(api, MemSessions()).verify('T1', 'sora_bulanan');
    expect(q.active, true);
    expect(seen, ['POST /subscription {purchase_token: T1, product_id: sora_bulanan}']);
  });
}
