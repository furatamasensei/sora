import 'package:sora/core/network/api_client.dart';

typedef LiveTicket = ({String token, String model});

/// A single-use ticket for one Gemini Live session (`POST /voice/live`, specs/034-gemini-live-voice/contracts):
/// the ticket, or null with the server's reason (503 = voice is not available now).
Future<(LiveTicket?, String)> fetchLiveTicket(ApiClient api, int tzMinutes) async {
  final r = await api.send('POST', '/voice/live', body: {'tz': tzMinutes});
  final d = r.data;
  if (r.ok && d is Map && d['token'] is String && d['model'] is String) {
    return ((token: d['token'] as String, model: d['model'] as String), '');
  }
  return (null, r.status == 503 ? 'unavailable' : r.error);
}
