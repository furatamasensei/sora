// Google Calendar for every device: the user lets the Sorarin server use their calendar once (it keeps the grant
// sealed); the phone, computers and glasses then reach it through the server.
import '../../../core/network/api_client.dart';
import '../../auth/data/google_auth.dart';

const calendarScope = 'https://www.googleapis.com/auth/calendar.events';

class CalendarRepository {
  CalendarRepository({required this._api, required this._google});
  final ApiClient _api;
  final GoogleAuth _google;

  Future<bool> connected() async {
    final r = await _api.get('/calendar/status');
    return r.ok && !r.fromCache && r.data is Map && (r.data as Map)['connected'] == true;
  }

  Future<bool> connect() async {
    final code = await _google.serverAuthCode(const [calendarScope]);
    if (code == null) return false;
    final ok = (await _api.send('POST', '/calendar/connect', body: {'code': code})).ok;
    if (!ok) return false;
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
