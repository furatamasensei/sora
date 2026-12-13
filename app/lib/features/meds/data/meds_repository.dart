// The account's medicines on the Sorarin server (`/meds`; Sora's `meds` tool writes the same). Reads come from memory
// (prefetched at sign-in), then the disk cache, then the network. Every load and change replans the dose reminders.
import 'dart:async';
import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../../core/prefs.dart';
import 'medicine.dart';
import 'meds_reminders.dart';

class MedsRepository {
  MedsRepository(this._api) {
    MedsReminders.onAction = _answer;
    _readPending();
  }

  final ApiClient _api;
  Map<String, Object?>? _memory;
  MedsData? _parsed;
  final _changes = StreamController<void>.broadcast();

  /// Changes that never reached the server (a dose marked offline, a switch flipped offline), sent on the next call.
  Map<String, Object?> _pending = {};
  static const _pendingKey = 'meds_pending';

  /// Emits whenever the medicines or the settings change from a fetch, a save or Sora.
  Stream<void> get changes => _changes.stream;

  /// The medicines known in memory, for a page's first frame; null before anything is known.
  MedsData? get snapshot => _parsed;

  void _setMemory(Map<String, Object?> m) {
    _memory = m;
    _parsed = MedsData.fromJson(m);
  }

  Future<MedsData?> cached() async {
    if (_parsed != null) return _parsed;
    final r = await _api.get('/meds', cachedOnly: true);
    return r.ok && r.data is Map ? MedsData.fromJson(r.data as Map) : null;
  }

  /// The server's medicines (the cached copy when offline); null when there is nothing at all.
  Future<({MedsData data, bool stale})?> fetch({bool force = false}) async {
    await _flush();
    final r = await _api.get('/meds', force: force);
    if (!r.ok || r.data is! Map) return null;
    if ((r.fromMemory || r.unchanged) && _parsed != null) {
      await _syncReminders(_parsed!);
      return (data: _parsed!, stale: false);
    }
    final data = MedsData.fromJson(r.data as Map);
    if (!r.fromCache) {
      _setMemory({...(r.data as Map).cast<String, Object?>()});
      _changes.add(null);
      await _syncReminders(_parsed!);
      return (data: _parsed!, stale: false);
    }
    return (data: data, stale: true);
  }

  /// Warms memory so the page opens with data and no loading, and so the dose reminders are planned before the page
  /// is ever opened.
  Future<void> prefetch() async {
    if (_memory == null) {
      final r = await _api.get('/meds', cachedOnly: true);
      if (r.ok && r.data is Map && _memory == null) _setMemory({...(r.data as Map).cast<String, Object?>()});
    }
    await fetch();
  }

  /// Saves medicines and the settings in one request (`null` deletes). A change the server never received (offline)
  /// is kept on this device and sent with the next call, so a dose marked there is not lost.
  Future<bool> save(Map<String, Object?> changes) async {
    // every page (Obat, Agenda) and the reminders follow at once; a refusal puts the old copy back
    final before = _memory;
    _apply(changes);
    final r = await _api.send('PUT', '/meds', body: changes);
    if (r.ok) return true;
    if (r.status != 0) {
      // refused (the data broke a rule): nothing to retry
      if (before != null) {
        _setMemory(before);
        _changes.add(null);
        unawaited(_syncReminders(_parsed!));
      }
      return false;
    }
    _pending.addAll(changes);
    writePref(_pendingKey, jsonEncode(_pending));
    return true;
  }

  /// Puts [changes] into memory and tells the pages; the reminders follow at once.
  void _apply(Map<String, Object?> changes) {
    _setMemory({...?_memory}..addAll(changes)..removeWhere((_, v) => v == null));
    _changes.add(null);
    unawaited(_syncReminders(_parsed!));
  }

  Future<void> _syncReminders(MedsData data) => MedsReminders.sync(data.meds, data.prefs);

  void _readPending() {
    final raw = readPref(_pendingKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final m = jsonDecode(raw);
      if (m is Map) _pending = {...m.cast<String, Object?>()};
    } catch (_) {} // unreadable: nothing was kept
  }

  /// Sends what was kept while offline; a failure leaves it for the next call.
  Future<void> _flush() async {
    if (_pending.isEmpty) return;
    final r = await _api.send('PUT', '/meds', body: _pending);
    if (!r.ok) return;
    _pending = {};
    writePref(_pendingKey, '');
  }

  /// A dose's notification was answered: taken now, or snoozed for a quarter of an hour.
  void _answer(String payload, String action) {
    final dose = medParsePayload(payload);
    if (dose == null) return;
    if (action == 'snooze') {
      MedsReminders.snooze(payload, DateTime.now().add(medRepeat));
      return;
    }
    if (action != 'taken') return;
    final med = _parsed?.meds[dose.id];
    if (med == null) return; // not loaded yet: the next load plans this dose again
    final now = DateTime.now();
    unawaited(save({dose.id: med.withTaken(dose.day, dose.part, medClock(now.hour, now.minute)).toJson()}));
  }

  void forget() {
    _memory = null;
    _parsed = null;
    _pending = {};
    writePref(_pendingKey, '');
  }

  /// Sora changed the medicines (`ChatEvent` kind `changed`, text `meds`): reload, so the page and the reminders
  /// follow without being opened.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where((e) => e.kind == 'changed' && e.text == 'meds')
      .asyncMap((_) => fetch(force: true))
      .listen(null);
}
