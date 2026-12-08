// Google Calendar for every device: the user lets the Sorarin server use their calendar once (it keeps the grant
// sealed); the phone and computers then reach it through the server.
import 'dart:async';

import '../../../core/network/api_client.dart';
import '../../auth/data/google_auth.dart';
import '../../integrations/data/integrations_repository.dart' show identityScopes;

const calendarScope = 'https://www.googleapis.com/auth/calendar.events';

class CalendarRepository {
  CalendarRepository({required this._api, required this._google});
  final ApiClient _api;
  final GoogleAuth _google;

  /// The last answer the server gave (null before any): the agenda's first frame shows its sync button from it.
  bool? known;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever the calendar connection status changes.
  Stream<void> get changes => _changes.stream;

  Future<bool> connected({bool force = false}) async {
    final r = await _api.get('/calendar/status', force: force);
    final fresh = r.ok && !r.fromCache && r.data is Map;
    if (fresh) {
      final next = (r.data as Map)['connected'] == true;
      if (known != next) {
        known = next;
        _changes.add(null);
      }
    }
    return fresh && known!;
  }

  Future<bool> connect() async {
    // The same install the Integrasi page does, so Calendar shows as installed there too.
    final code = await _google.serverAuthCode(const [calendarScope, ...identityScopes]);
    if (code == null) return false;
    final ok = (await _api.send('POST', '/integrations/calendar/install', body: {'code': code})).ok;
    if (!ok) return false;
    _api.invalidate('/calendar/status');
    known = true;
    _changes.add(null);
    try {
      await _api.send('POST', '/agenda/sync');
    } catch (_) {}
    return true;
  }

  /// A short event that notifies at `at` (false when the calendar is not connected).
  Future<bool> remind(String title, DateTime at) async {
    String iso(DateTime t) {
      final o = t.timeZoneOffset;
      String two(int n) => n.abs().toString().padLeft(2, '0');
      return '${t.toIso8601String().split('.').first}${o.isNegative ? '-' : '+'}${two(o.inHours)}:${two(o.inMinutes % 60)}';
    }

    final r = await _api.send('POST', '/calendar/events', body: {
      'summary': title,
      'start': {'dateTime': iso(at)},
      'end': {'dateTime': iso(at.add(const Duration(minutes: 10)))},
      'reminders': {
        'useDefault': false,
        'overrides': [
          {'method': 'popup', 'minutes': 0},
        ],
      },
    });
    return r.ok;
  }
}
