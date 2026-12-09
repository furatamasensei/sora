import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../../support/fake_server.dart';

void main() {
  test('the quota row reads only what the server shows', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'aktif': true,
      'persen': 37,
      'reset': '2026-12-31',
      'tingkat': 'max',
      'batas_harian': null,
      'model': ['anthropic/claude-haiku-5.5', 'anthropic/claude-sonnet-5.5'],
    })));
    final q = await SubscriptionRepository(api, MemSessions()).quota();
    expect((q!.active, q.percent, q.reset), (true, 37, DateTime(2026, 12, 31)));
    expect((q.tier, q.paid, q.picksModel), ('max', true, true));
    expect(q.models, hasLength(2));
    expect(q.dailyLeft, isNull);
  });

  test('a Free account carries its remaining messages and no paid plan', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'aktif': true,
      'persen': 0,
      'reset': null,
      'tingkat': 'free',
      'batas_harian': {'sisa': 7, 'reset': '2026-12-05'},
      'model': ['free/one:free'],
    })));
    final q = await SubscriptionRepository(api, MemSessions()).quota();
    expect((q!.paid, q.dailyLeft, q.dailyReset), (false, 7, '2026-12-05'));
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

  test('the payment options carry Dodo only', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'aktif': true,
      'sumber': 'dodo',
      'dodo': {'tersedia': true, 'harga_usd': 10},
      'paket': [
        {'tingkat': 'pro', 'usd': 10, 'play': 'sora_bulanan'},
      ],
    })));
    final o = await SubscriptionRepository(api, MemSessions()).payments();
    expect((o!.active, o.source, o.dodo.available), (true, 'dodo', true));
    expect(o.tiers.single.usd, 10);
  });

  test('the payment options list the four plans and the current one', () async {
    final api = apiOn(ScriptedServer((m, p, b) => (200, {
      'aktif': true,
      'tingkat': 'pro',
      'paket': [
        {'tingkat': 'free', 'usd': 0, 'play': ''},
        {'tingkat': 'pro', 'usd': 10, 'play': 'sora_bulanan'},
        {'tingkat': 'max', 'usd': 100, 'play': 'sora_max'},
        {'tingkat': 'ultra', 'usd': 200, 'play': 'sora_ultra'},
      ],
    })));
    final o = await SubscriptionRepository(api, MemSessions()).payments();
    expect(o!.tiers.map((t) => t.id), ['free', 'pro', 'max', 'ultra']);
    expect((o.tier, o.defaultTier()!.id), ('pro', 'pro'));
    expect(o.offer('ultra')!.play, 'sora_ultra');
  });

  test('a subscription checkout always posts Dodo and returns the hosted url', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'url': 'https://dodo.test/x'});
    }));
    final url = await SubscriptionRepository(api, MemSessions()).checkoutSubscription();
    expect(url, 'https://dodo.test/x');
    expect(seen, ['POST /payments/checkout {provider: dodo, jenis: langganan}']);
  });

  test('a plan is named in the checkout, so Dodo opens the right tier', () async {
    final seen = <Object?>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      seen.add('$m $p $b');
      return (200, {'url': 'https://dodo.test/x'});
    }));
    await SubscriptionRepository(api, MemSessions()).checkoutSubscription(tier: 'ultra');
    expect(seen, ['POST /payments/checkout {provider: dodo, jenis: langganan, tingkat: ultra}']);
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
