// The account's subscription as the app sees it (specs/008-subscription-quota): whether it is open, how much of the
// period's AI quota is used (a percentage only), and the Play purchase handed to the server to check with Google.
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/session_store.dart';

class Quota {
  const Quota({required this.active, required this.percent, this.reset});
  final bool active;

  /// 0–100 of the period's quota used.
  final int percent;

  /// The day the quota fills again (the subscription renews); null without a paid period.
  final DateTime? reset;

  static Quota fromJson(Map<dynamic, dynamic> j) => Quota(
    active: j['aktif'] == true,
    percent: (j['persen'] as num?)?.toInt().clamp(0, 100) ?? 0,
    reset: DateTime.tryParse(j['reset'] as String? ?? ''),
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

  /// The account's quota row; null when the server could not be reached and nothing was cached.
  Future<Quota?> quota() async {
    final r = await _api.get('/quota');
    return r.ok && r.data is Map ? Quota.fromJson(r.data! as Map) : null;
  }

  /// What Play keeps as the buyer (`obfuscatedAccountId`): SHA-256 of the account's `sub` from the session token, so
  /// the server can tell the purchase belongs to this account. Null when signed out.
  Future<String?> accountId() async {
    final parts = (await _sessions.read())?.split('.');
    if (parts == null || parts.length != 3) return null;
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map;
    final sub = payload['sub'] as String?;
    return sub == null ? null : sha256.convert(utf8.encode(sub)).toString();
  }

  /// Hands a Play purchase to the server, which checks it with Google; the new quota row when it is good.
  Future<Quota> verify(String purchaseToken, String productId) async {
    final r = await _api.send(
      'POST',
      '/subscription',
      body: {'purchase_token': purchaseToken, 'product_id': productId},
    );
    if (r.ok && r.data is Map) return Quota.fromJson(r.data! as Map);
    throw SubscriptionError(r);
  }
}
