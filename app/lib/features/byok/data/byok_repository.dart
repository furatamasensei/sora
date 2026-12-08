// The account's provider keys and capability routes (specs/025-byok). A key goes in and never comes back; reads come
// from the prefetched snapshot, then the disk cache, then the network.
import 'dart:async';

import '../../../core/network/api_client.dart';
import '../../subscription/data/subscription_repository.dart';
import 'byok_models.dart';

class ByokRepository {
  ByokRepository(this._api, {this._subscription});
  final ApiClient _api;

  /// The plan readout, refreshed after a write: a chat key opens the paid features, so Settings follows at once.
  final SubscriptionRepository? _subscription;
  ByokSnapshot? _last;

  /// What the page drew last, for its first frame; null before anything is known.
  ByokSnapshot? get snapshot => _last;

  /// Warms the page: the disk cache at once, then the network.
  Future<void> prefetch() async {
    if (_last == null) {
      final r = await _api.get('/keys', cachedOnly: true);
      _read(r);
    }
    await fetch();
  }

  Future<bool> fetch({bool force = false}) async => _read(await _api.get('/keys', force: force));

  /// Saves a key; the server has already called the provider to check it.
  Future<ApiResponse> add(String provider, String key) async =>
      _answer(await _api.send('POST', '/keys', body: {'provider': provider, 'key': key}));

  Future<ApiResponse> remove(String provider) async => _answer(await _api.send('DELETE', '/keys/$provider'));

  /// Sets which provider and model serve [capability]; a null provider gives it back to Sora.
  Future<ApiResponse> setRoute(String capability, String? provider, {String model = ''}) async =>
      _answer(await _api.send('PUT', '/keys/routes', body: {
        'kemampuan': capability,
        'provider': provider,
        'model': model,
      }));

  /// The provider's own model list; null when the server could not fetch it.
  Future<List<String>?> models(String provider) async {
    final r = await _api.get('/keys/$provider/models');
    final list = r.ok && r.data is Map ? (r.data! as Map)['model'] : null;
    return list is List ? [for (final m in list) if (m is String) m] : null;
  }

  void forget() => _last = null;

  ApiResponse _answer(ApiResponse r) {
    if (_read(r)) {
      _api.invalidate('/quota');
      unawaited(_subscription?.quota(force: true) ?? Future.value(null));
    }
    return r;
  }

  bool _read(ApiResponse r) {
    if (!r.ok) return false;
    if ((r.fromMemory || r.unchanged) && _last != null) return true;
    final snapshot = ByokSnapshot.fromJson(r.data);
    if (snapshot == null) return false;
    _last = snapshot;
    return true;
  }
}
