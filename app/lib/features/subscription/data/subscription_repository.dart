// The account's subscription as the app sees it (specs/008-subscription-quota, specs/020-external-payments): whether
// it is open, how much of the period's AI quota is used (a percentage only), the Play purchase handed to the server
// to check with Google, and the desktop/web providers' checkout, credits and cancellation.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/session_store.dart';

class Quota {
  const Quota({
    required this.active,
    required this.percent,
    this.reset,
    this.tier = 'pro',
    this.dailyLeft,
    this.dailyReset,
    this.models = const [],
    this.bonus = 0,
  });
  final bool active;

  /// 0–100 of the period's quota used.
  final int percent;

  /// The day the quota fills again (the subscription renews); null without a paid period.
  final DateTime? reset;

  /// `free`, `pro`, `max` or `ultra` (specs/024-subscription-tiers).
  final String tier;

  /// The Free tier's messages left today; null on a paid period.
  final int? dailyLeft;

  /// The Free tier's day it fills again (`2026-12-05`).
  final String? dailyReset;

  /// The models this tier may run, first is the default.
  final List<String> models;

  /// Referral +50% stacks active this period (specs/017-referral).
  final int bonus;

  bool get paid => tier != 'free';
  bool get picksModel => tier == 'max' || tier == 'ultra';

  static Quota fromJson(Map<dynamic, dynamic> j) => Quota(
    active: j['aktif'] == true,
    percent: (j['persen'] as num?)?.toInt().clamp(0, 100) ?? 0,
    reset: DateTime.tryParse(j['reset'] as String? ?? ''),
    tier: j['tingkat'] as String? ?? 'pro',
    dailyLeft: switch (j['batas_harian']) {
      final Map m => (m['sisa'] as num?)?.toInt(),
      _ => null,
    },
    dailyReset: switch (j['batas_harian']) {
      final Map m => m['reset'] as String?,
      _ => null,
    },
    models: switch (j['model']) {
      final List l => [
        for (final m in l)
          if (m is String) m,
      ],
      _ => const [],
    },
    bonus: (j['bonus'] as num?)?.toInt() ?? 0,
  );
}

/// One external provider as `GET /payments` reports it.
class PaymentMethod {
  const PaymentMethod({required this.available, this.priceIdr, this.priceUsd});
  final bool available;
  final int? priceIdr;
  final double? priceUsd;

  static PaymentMethod fromJson(Map<dynamic, dynamic> j) =>
      PaymentMethod(available: j['tersedia'] == true, priceIdr: (j['harga_idr'] as num?)?.toInt(), priceUsd: (j['harga_usd'] as num?)?.toDouble());
}

class CreditPack {
  const CreditPack({required this.idr, required this.usd});
  final int idr;
  final double usd;

  static CreditPack fromJson(Map<dynamic, dynamic> j) => CreditPack(idr: (j['idr'] as num?)?.toInt() ?? 0, usd: (j['usd'] as num?)?.toDouble() ?? 0);
}

/// One plan on the upgrade page: its id, what each provider charges, and the Play product that sells it.
class TierOffer {
  const TierOffer({required this.id, required this.usd, required this.idr, required this.play});
  final String id;
  final double usd;
  final int idr;
  final String play;

  bool get free => usd <= 0;

  static TierOffer fromJson(Map<dynamic, dynamic> j) => TierOffer(
    id: j['tingkat'] as String? ?? 'pro',
    usd: (j['usd'] as num?)?.toDouble() ?? 0,
    idr: (j['idr'] as num?)?.toInt() ?? 0,
    play: j['play'] as String? ?? '',
  );
}

/// What the subscribe and credits pages may offer, and which source is active now.
class PaymentOptions {
  const PaymentOptions({
    required this.active,
    required this.source,
    required this.xendit,
    required this.dodo,
    required this.packs,
    this.manage = false,
    this.tier = 'free',
    this.tiers = const [],
  });

  final bool active;
  final String? source;

  /// The active source is Xendit or Dodo: the profile may offer "Kelola langganan".
  final bool manage;
  final PaymentMethod xendit;
  final PaymentMethod dodo;
  final List<CreditPack> packs;

  /// Which plan the account is on now.
  final String tier;

  /// The four plans, cheapest first.
  final List<TierOffer> tiers;

  bool get anyAvailable => xendit.available || dodo.available;

  /// The plan to preselect: the current paid one, else the first paid one (a Free account has nothing to buy for
  /// its current plan, so the page starts at Pro).
  TierOffer? defaultTier() {
    final current = offer(tier);
    if (current != null && !current.free) return current;
    return tiers.where((o) => !o.free).firstOrNull ?? current;
  }

  TierOffer? offer(String? id) => tiers.where((o) => o.id == id).firstOrNull;

  /// The provider the page picks first: Xendit for an Indonesian device, Dodo otherwise.
  String? defaultProvider(String languageCode) {
    final indonesian = languageCode == 'id';
    if (xendit.available && (indonesian || !dodo.available)) return 'xendit';
    if (dodo.available) return 'dodo';
    if (xendit.available) return 'xendit';
    return null;
  }

  static PaymentOptions? fromJson(Map<dynamic, dynamic> j) {
    final packs = j['kredit'];
    final tiers = j['paket'];
    return PaymentOptions(
      active: j['aktif'] == true,
      source: j['sumber'] as String?,
      manage: j['kelola'] == true,
      tier: j['tingkat'] as String? ?? 'free',
      xendit: PaymentMethod.fromJson((j['xendit'] as Map?) ?? const {}),
      dodo: PaymentMethod.fromJson((j['dodo'] as Map?) ?? const {}),
      packs: packs is List
          ? [
              for (final p in packs)
                if (p is Map) CreditPack.fromJson(p),
            ]
          : const [],
      tiers: tiers is List
          ? [
              for (final t in tiers)
                if (t is Map) TierOffer.fromJson(t),
            ]
          : const [],
    );
  }
}

/// A checkout the server created: a hosted page to open, or a QRIS code to show.
class Checkout {
  const Checkout({this.url, this.id, this.qr, this.expires, this.usd});
  final String? url;
  final String? id;
  final String? qr;
  final DateTime? expires;
  final double? usd;

  static Checkout fromJson(Map<dynamic, dynamic> j) => Checkout(
    url: j['url'] as String?,
    id: j['id'] as String?,
    qr: j['qr'] as String?,
    expires: switch (j['kedaluwarsa']) {
      final num n => DateTime.fromMillisecondsSinceEpoch(n.toInt() * 1000),
      _ => null,
    },
    usd: (j['usd'] as num?)?.toDouble(),
  );
}

/// One QRIS order's progress: menunggu, lunas or kedaluwarsa.
class CreditStatus {
  const CreditStatus({required this.status, this.qr, this.expires});
  final String status;
  final String? qr;
  final DateTime? expires;

  bool get paid => status == 'lunas';
  bool get expired => status == 'kedaluwarsa';

  static CreditStatus fromJson(Map<dynamic, dynamic> j) => CreditStatus(
    status: j['status'] as String? ?? 'menunggu',
    qr: j['qr'] as String?,
    expires: switch (j['kedaluwarsa']) {
      final num n => DateTime.fromMillisecondsSinceEpoch(n.toInt() * 1000),
      _ => null,
    },
  );
}

/// The server refused a purchase; the page shows [userError] of its response in the app's language.
class SubscriptionError implements Exception {
  const SubscriptionError(this.response);
  final ApiResponse response;
}

class SubscriptionRepository {
  SubscriptionRepository(this._api, this._sessions);
  final ApiClient _api;
  final SessionStore _sessions;

  /// The last quota row read (prefetched at launch, see AppCubit): pages draw from it at once, no shift while a
  /// fresh read is on its way.
  final last = ValueNotifier<Quota?>(null);

  /// The last provider options read (settings/profile): the credits page opens with its packs at once.
  final lastPayments = ValueNotifier<PaymentOptions?>(null);

  /// Last quota from memory or disk cache without network I/O; null when never fetched yet.
  Future<Quota?> cachedQuota() async {
    if (last.value != null) return last.value;
    final r = await _api.get('/quota', cachedOnly: true);
    final q = r.ok && r.data is Map ? Quota.fromJson(r.data! as Map) : null;
    if (q != null) last.value = q;
    return q;
  }

  /// The account's quota row; null when the server could not be reached and nothing was cached.
  Future<Quota?> quota({bool force = false}) async {
    final r = await _api.get('/quota', force: force);
    if ((r.fromMemory || r.unchanged) && last.value != null) return last.value;
    final q = r.ok && r.data is Map ? Quota.fromJson(r.data! as Map) : null;
    if (q != null) last.value = q;
    return q;
  }

  /// Play's prices from the last read (product id's tier → price text), kept on the device so the plan cards draw
  /// their final text at once.
  Map<String, String> playPrices = const {};
  static const _pricesKey = 'play_prices';

  /// Warms the plans page at sign-in: the device's copy of the options and Play prices at once, then the network.
  Future<void> prefetch() async {
    if (lastPayments.value == null) {
      final r = await _api.get('/payments', cachedOnly: true);
      if (r.ok && r.data is Map) lastPayments.value = PaymentOptions.fromJson(r.data! as Map);
    }
    if (playPrices.isEmpty) {
      final raw = (await SharedPreferences.getInstance()).getString(_pricesKey);
      try {
        if (raw != null) playPrices = (jsonDecode(raw) as Map).cast<String, String>();
      } on Object {
        // an unreadable copy is only a slower first draw
      }
    }
    await payments();
  }

  /// Keeps Play's latest prices, in memory and on the device.
  Future<void> keepPlayPrices(Map<String, String> prices) async {
    if (prices.isEmpty) return;
    playPrices = prices;
    await (await SharedPreferences.getInstance()).setString(_pricesKey, jsonEncode(prices));
  }

  /// Provider availability, prices and credit packs; null when the server could not be reached.
  Future<PaymentOptions?> payments({bool force = false}) async {
    final r = await _api.get('/payments', force: force);
    if ((r.fromMemory || r.unchanged) && lastPayments.value != null) return lastPayments.value;
    final p = r.ok && r.data is Map ? PaymentOptions.fromJson(r.data! as Map) : null;
    if (p != null) lastPayments.value = p;
    return p;
  }

  /// What Play keeps as the buyer (`obfuscatedAccountId`): the account id the server sent with the session (SHA-256
  /// of the account's `sub`), so it can tell the purchase belongs to this account. Null when signed out.
  Future<String?> accountId() => _sessions.account();

  /// Hands a Play purchase to the server, which checks it with Google; the new quota row when it is good.
  Future<Quota> verify(String purchaseToken, String productId) async {
    final r = await _api.send('POST', '/subscription', body: {'purchase_token': purchaseToken, 'product_id': productId});
    if (r.ok && r.data is Map) {
      _api.invalidate('/quota');
      _api.invalidate('/payments');
      final q = Quota.fromJson(r.data! as Map);
      last.value = q;
      return q;
    }
    throw SubscriptionError(r);
  }

  /// Creates a hosted subscription checkout for [tier] at [provider] (`xendit` or `dodo`).
  Future<Checkout> checkoutSubscription(String provider, {String? tier}) async {
    final r = await _api.send('POST', '/payments/checkout', body: {'provider': provider, 'jenis': 'langganan', 'tingkat': ?tier});
    if (r.ok && r.data is Map) {
      final checkout = Checkout.fromJson(r.data! as Map);
      if (checkout.url != null) return checkout;
    }
    throw SubscriptionError(r);
  }

  /// Creates a QRIS order for [idr] of extra quota (active accounts only).
  Future<Checkout> buyCredits(int idr) async {
    final r = await _api.send('POST', '/payments/checkout', body: {'provider': 'xendit', 'jenis': 'kredit', 'idr': idr});
    if (r.ok && r.data is Map) {
      final checkout = Checkout.fromJson(r.data! as Map);
      if (checkout.id != null && checkout.qr != null) return checkout;
    }
    throw SubscriptionError(r);
  }

  /// One credit order's status; null when the server could not be reached.
  Future<CreditStatus?> credit(String id) async {
    final r = await _api.get('/payments/credits/$id', force: true);
    return r.ok && r.data is Map ? CreditStatus.fromJson(r.data! as Map) : null;
  }

  /// Stops the next external charge; the paid period stays open. Refusal -> [SubscriptionError].
  Future<void> cancel() async {
    final r = await _api.send('POST', '/payments/cancel');
    if (!r.ok) throw SubscriptionError(r);
    _api.invalidate('/quota');
    _api.invalidate('/payments');
  }

  /// Clears in-memory subscription state on sign-out so the next account never sees it.
  void forget() {
    last.value = null;
    lastPayments.value = null;
  }
}
