// Google Play Billing for the one monthly subscription. Only purchases that went through reach `purchases`; the server
// checks each with Google before the app opens (the app never decides that on its own).
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:in_app_purchase/in_app_purchase.dart';

/// The Play Console product id of the subscription.
const storeProduct = 'sora_bulanan';

class StorePurchase {
  const StorePurchase({required this.token, required this.product, required this.complete});

  /// Play's purchase token (what the server checks with Google).
  final String token;
  final String product;

  /// Tells Play the purchase was delivered; called only after the server confirmed it.
  final Future<void> Function() complete;
}

abstract interface class SubscriptionStore {
  Stream<StorePurchase> get purchases;

  /// The purchase sheet closed without a purchase: true when the buyer cancelled it, false when Play failed.
  Stream<bool> get notBought;

  /// The price as Play shows it in the buyer's currency; null when the product cannot be loaded.
  Future<String?> price();

  /// Opens Play's purchase sheet for this account; false when it could not open.
  Future<bool> buy(String accountId);

  /// Earlier purchases of this Play account come through `purchases` again; false when it has none.
  Future<bool> restore();
}

class PlayStore implements SubscriptionStore {
  PlayStore([InAppPurchase? iap]) : _iap = iap ?? InAppPurchase.instance;
  final InAppPurchase _iap;
  ProductDetails? _product;

  @override
  Stream<StorePurchase> get purchases => _iap.purchaseStream.expand(
    (list) => [
      for (final p in list)
        if (p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored)
          StorePurchase(
            token: p.verificationData.serverVerificationData,
            product: p.productID,
            complete: () async {
              if (p.pendingCompletePurchase) await _iap.completePurchase(p);
            },
          ),
    ],
  );

  @override
  Stream<bool> get notBought => _iap.purchaseStream.expand(
    (list) => [
      for (final p in list)
        if (p.status == PurchaseStatus.canceled)
          true
        else if (p.status == PurchaseStatus.error)
          ...() {
            debugPrint('pembelian Play gagal: ${p.error}'); // l10n-ignore: log line
            return const [false];
          }(),
    ],
  );

  Future<ProductDetails?> _load() async {
    if (_product != null) return _product;
    if (!await _iap.isAvailable()) return null;
    final r = await _iap.queryProductDetails({storeProduct});
    return _product = r.productDetails.where((p) => p.id == storeProduct).firstOrNull;
  }

  @override
  Future<String?> price() async => (await _load())?.price;

  @override
  Future<bool> buy(String accountId) async {
    final p = await _load();
    if (p == null) return false;
    return _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p, applicationUserName: accountId));
  }

  @override
  Future<bool> restore() async {
    // restorePurchases hands what it found over the purchase stream, an empty list too
    final found = _iap.purchaseStream.first;
    await _iap.restorePurchases();
    return (await found).isNotEmpty;
  }
}
