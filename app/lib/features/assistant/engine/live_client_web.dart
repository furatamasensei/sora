// A browser tab's voice session: the browser's own audio worklet and AudioContext (live_web.dart), behind the same
// `liveClient` the phone and the computer use, so the chat and the engine share one client everywhere.
import 'dart:async';

import 'package:sora/core/network/api_client.dart';

import 'live_events.dart';
import 'live_web.dart';

/// The tab's one voice session.
final liveClient = _WebLiveClient();

class _WebLiveClient {
  Stream<LiveEvent> get events => liveWeb.events;

  /// The session hears the mic itself, as on the phone.
  bool get active => liveWeb.active;

  Future<void> start(ApiClient? api) => liveWeb.start(api);

  void stop() => liveWeb.stop();
}
