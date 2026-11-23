// The account's money records on the Sorarin server (`/finance`; Sora's `keuangan` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network, like the notes.
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import 'classifier.dart';
import 'txn.dart';

class FinanceRepository {
  FinanceRepository(this._api) : classifier = Classifier(_api);
  final ApiClient _api;
  final Classifier classifier;
  Map<String, Object?>? _memory;

  FinData? get snapshot => _memory == null ? null : FinData.fromJson(_memory);

  Future<FinData?> cached() async {
    if (_memory != null) return snapshot;
    final r = await _api.get('/finance', cachedOnly: true);
    return r.ok ? FinData.fromJson(r.data) : null;
  }

  Future<({FinData data, bool stale})?> fetch() async {
    final r = await _api.get('/finance');
    if (!r.ok || r.data is! Map) return null;
    if (!r.fromCache) _memory = {...(r.data as Map).cast<String, Object?>()};
    return (data: FinData.fromJson(r.data), stale: r.fromCache);
  }

  Future<void> prefetch() async {
    if (_memory == null) {
      final r = await _api.get('/finance', cachedOnly: true);
      if (r.ok && r.data is Map) _memory ??= {...(r.data as Map).cast<String, Object?>()};
    }
    await fetch();
  }

  /// Saves entries in one request (`null` deletes): server JSON per id.
  Future<bool> saveAll(Map<String, Object?> changes) async {
    final ok = (await _api.send('PUT', '/finance', body: changes)).ok;
    if (ok) {
      final m = {...?_memory};
      changes.forEach((k, v) => v == null ? m.remove(k) : m[k] = v);
      _memory = m;
    }
    return ok;
  }

  /// Stores a receipt photo (`/attachments`); its id, or null when refused or offline.
  Future<String?> uploadReceipt(Uint8List bytes, String mime) async {
    final r = await _api.upload('/attachments', bytes, mime: mime, name: 'struk.${mime.split('/').last}');
    final id = r.data is Map ? (r.data as Map)['id'] : null;
    return r.ok && id is String ? id : null;
  }

  Future<Uint8List?> receipt(String id) async => (await _api.download('/attachments/$id')).$2;

  void forget() => _memory = null;
}
