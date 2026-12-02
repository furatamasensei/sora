import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/subscription/bloc/subscribe_cubit.dart';
import 'package:sora/features/subscription/data/play_store.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../../support/recording_analytics.dart';

class MockRepo extends Mock implements SubscriptionRepository {}

/// Play as the test drives it: `bought` adds a purchase to the stream.
class FakeStore implements SubscriptionStore {
  final _purchases = StreamController<StorePurchase>.broadcast();
  final completed = <String>[];
  String? buyer;
  var past = true; // this Play account bought before
  Object? playDown;

  final _notBought = StreamController<bool>.broadcast();
  void closedSheet({required bool cancelled}) => _notBought.add(cancelled);

  @override
  Stream<bool> get notBought => _notBought.stream;

  void bought(String token) => _purchases.add(StorePurchase(token: token, product: storeProduct, complete: () async => completed.add(token)));

  @override
  Stream<StorePurchase> get purchases => _purchases.stream;
  @override
  Future<String?> price() async => 'Rp165.000';
  @override
  Future<bool> buy(String accountId) async {
    buyer = accountId;
    return true;
  }

  @override
  Future<bool> restore() async {
    if (playDown != null) throw playDown!;
    if (past) bought('OLD');
    return past;
  }
}

void main() {
  late MockRepo repo;
  late FakeStore store;
  var opened = 0;

  setUp(() {
    repo = MockRepo();
    store = FakeStore();
    opened = 0;
    when(() => repo.accountId()).thenAnswer((_) async => 'acc');
  });

  SubscribeCubit cubit() => SubscribeCubit(repo, store, onActive: () async => opened++);

  test('the purchase funnel reaches analytics', () async {
    final seen = RecordingAnalytics();
    when(() => repo.verify('T1', storeProduct)).thenThrow(const SubscriptionError('pembelian ini milik akun lain'));
    when(() => repo.verify('OLD', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = SubscribeCubit(repo, store, onActive: () async => opened++, analytics: seen);
    await c.load();
    await c.buy();
    store.bought('T1');
    await pumpEventQueue();
    await c.restore();
    await pumpEventQueue();
    expect(seen.events, ['subscribe_view', 'subscribe_start', 'subscribe_failed', 'subscribe_restore', 'subscribe_success']);
  });

  test('shows the price, buys as this account, and opens the app once the server confirms', () async {
    when(() => repo.verify('T1', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = cubit();
    await c.load();
    expect(c.state.price, 'Rp165.000');
    await c.buy();
    expect(store.buyer, 'acc');
    store.bought('T1');
    await pumpEventQueue();
    expect(opened, 1);
    expect(store.completed, ['T1']);
  });

  test('a purchase the server refuses stays uncompleted and says why', () async {
    when(() => repo.verify('T1', storeProduct)).thenThrow(const SubscriptionError('pembelian ini milik akun lain'));
    final c = cubit();
    store.bought('T1');
    await pumpEventQueue();
    expect((opened, c.state.error), (0, 'pembelian ini milik akun lain'));
    expect(store.completed, isEmpty);
  });

  test('restore hands an earlier purchase to the server', () async {
    when(() => repo.verify('OLD', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = cubit();
    await c.restore();
    await pumpEventQueue();
    expect(opened, 1);
  });

  test('closing the Play sheet gives the buttons back; a Play failure says so', () async {
    final c = cubit();
    await c.buy();
    store.closedSheet(cancelled: true);
    await pumpEventQueue();
    expect((c.state.busy, c.state.error), (false, ''));
    await c.buy();
    store.closedSheet(cancelled: false);
    await pumpEventQueue();
    expect((c.state.busy, c.state.error), (false, 'Pembelian belum berhasil. Coba lagi.'));
    expect(opened, 0);
  });

  test('restore with nothing to restore, or Play down, gives the buttons back with the reason', () async {
    final c = cubit();
    store.past = false;
    await c.restore();
    expect((c.state.busy, c.state.error), (false, 'Belum ada langganan di akun Google Play ini.'));
    store.playDown = Exception('BillingResponse.serviceUnavailable');
    await c.restore();
    expect((c.state.busy, c.state.error), (false, 'Google Play belum bisa dibuka. Coba lagi.'));
    expect(opened, 0);
  });

  test('without a store (computer): "Cek lagi" opens the app once the phone bought it', () async {
    when(() => repo.quota()).thenAnswer((_) async => const Quota(active: false, percent: 0));
    final c = SubscribeCubit(repo, null, onActive: () async => opened++);
    await c.check();
    expect((opened, c.state.error), (0, 'Belum ada langganan aktif di akun ini.'));
    when(() => repo.quota()).thenAnswer((_) async => const Quota(active: true, percent: 0));
    await c.check();
    expect(opened, 1);
  });
}
