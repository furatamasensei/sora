// The account's money records on the Sorarin server (`/finance`; Sora's `keuangan` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network, like the notes.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import 'classifier.dart';
import 'debt_reminders.dart';
import 'fin_filter.dart';
import 'txn.dart';

class FinanceRepository {
  FinanceRepository(this._api) : classifier = Classifier(_api);
  final ApiClient _api;
  final Classifier classifier;
  Map<String, Object?>? _memory;
  FinData? _parsed;
  final _changes = StreamController<void>.broadcast();

  void _setMemory(Map<String, Object?> m) {
    _memory = m;
    _parsed = FinData.fromJson(m);
  }

  /// Emits whenever finance data changes from a fetch, local save, or Sora event.
  Stream<void> get changes => _changes.stream;

  FinData? get snapshot => _parsed;

  Future<FinData?> cached() async {
    if (_parsed != null) return _parsed;
    final r = await _api.get('/finance', cachedOnly: true);
    return r.ok ? FinData.fromJson(r.data) : null;
  }

  Future<({FinData data, bool stale})?> fetch({bool force = false}) async {
    final r = await _api.get('/finance', force: force);
    if (!r.ok || r.data is! Map) return null;
    if ((r.fromMemory || r.unchanged) && _parsed != null) return (data: _parsed!, stale: false);
    if (!r.fromCache) {
      _setMemory({...(r.data as Map).cast<String, Object?>()});
      _changes.add(null);
      return (data: _parsed!, stale: false);
    }
    return (data: FinData.fromJson(r.data), stale: true);
  }

  /// The dashboard's filter as last chosen on this device (read by the prefetch, so the page starts with it).
  FinFilter filter = const FinFilter();
  static const _filterKey = 'finance_filter';

  Future<void> saveFilter(FinFilter f) async {
    filter = f;
    try {
      await (await SharedPreferences.getInstance()).setString(_filterKey, jsonEncode(f.toJson()));
    } catch (_) {} // no preferences (a test): only this device forgets the filter
  }

  Future<void> prefetch() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_filterKey);
      if (s != null) filter = FinFilter.fromJson(jsonDecode(s));
    } catch (_) {}
    if (_memory == null) {
      final r = await _api.get('/finance', cachedOnly: true);
      if (r.ok && r.data is Map && _memory == null) _setMemory({...(r.data as Map).cast<String, Object?>()});
    }
    // a debt Sora recorded (here or on another device) gets its due-date reminder without opening Keuangan
    final f = await fetch();
    if (f != null) await DebtReminders.sync(f.data.debts);
  }

  /// Saves entries in one request (`null` deletes): server JSON per id.
  Future<bool> saveAll(Map<String, Object?> changes) async {
    final ok = (await _api.send('PUT', '/finance', body: changes)).ok;
    if (ok) {
      final m = {...?_memory};
      changes.forEach((k, v) => v == null ? m.remove(k) : m[k] = v);
      _setMemory(m);
      _changes.add(null);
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

  void forget() {
    _memory = null;
    _parsed = null;
  }

  /// Sora changed a debt (`ChatEvent` kind `changed`, text `finance`): reload, so its due-date reminder is scheduled
  /// without opening Keuangan.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where((e) => e.kind == 'changed' && e.text == 'finance')
      .asyncMap((_) async {
        final f = await fetch(force: true);
        if (f != null) await DebtReminders.sync(f.data.debts);
      })
      .listen(null);
}
