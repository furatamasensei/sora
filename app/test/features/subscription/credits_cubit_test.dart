import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/subscription/bloc/credits_cubit.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

class MockRepo extends Mock implements SubscriptionRepository {}

const options = PaymentOptions(
  active: true,
  source: 'xendit',
  xendit: PaymentMethod(available: true, priceIdr: 165000),
  dodo: PaymentMethod(available: false, priceUsd: 10),
  packs: [CreditPack(idr: 25000, usd: 1.5), CreditPack(idr: 50000, usd: 3)],
);

void main() {
  late MockRepo repo;

  setUp(() {
    repo = MockRepo();
    when(() => repo.lastPayments).thenReturn(ValueNotifier(options));
    when(() => repo.payments()).thenAnswer((_) async => options);
  });

  test('opens from the last read, with the first pack chosen', () async {
    final c = CreditsCubit(repo);
    expect(c.state.options, options);
    expect(c.state.selected, 25000);
    await c.load();
    expect(c.state.selected, 25000);
  });

  test('buying shows the QR and a paid poll refreshes the quota once', () async {
    var paid = 0;
    var polls = 0;
    when(() => repo.buyCredits(25000)).thenAnswer(
      (_) async => Checkout(id: 'o1', qr: '000201', usd: 1.5),
    );
    when(() => repo.credit('o1')).thenAnswer((_) async {
      polls++;
      return CreditStatus(status: polls > 1 ? 'lunas' : 'menunggu');
    });
    final c = CreditsCubit(
      repo,
      onPaid: () async => paid++,
      pollEvery: const Duration(milliseconds: 5),
    );
    await c.load();
    await c.buy();
    expect((c.state.order?.qr, c.state.status?.status), ('000201', 'menunggu'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(c.state.status?.paid, true);
    expect(paid, 1);
  });

  test('an expired QR stops polling and offers another pack', () async {
    when(() => repo.buyCredits(25000)).thenAnswer(
      (_) async => Checkout(id: 'o1', qr: '000201', usd: 1.5),
    );
    when(() => repo.credit('o1')).thenAnswer((_) async => const CreditStatus(status: 'kedaluwarsa'));
    final c = CreditsCubit(repo, pollEvery: const Duration(milliseconds: 5));
    await c.load();
    await c.buy();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(c.state.status?.expired, true);
    c.reset();
    expect((c.state.order, c.state.selected), (null, 25000));
  });

  test('a refused order keeps the packs and says why', () async {
    when(() => repo.buyCredits(25000)).thenThrow(const SubscriptionError(ApiResponse(409, {'code': 'not_active'})));
    final c = CreditsCubit(repo);
    await c.load();
    await c.buy();
    expect(c.state.refusal?.status, 409);
    expect(c.state.order, null);
  });
}
