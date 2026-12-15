// A browser tab's parts: the cache lives in memory, Sora's brain is the server's turn, and there is no store to buy
// from or file to update.
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';

import 'package:sora/core/analytics.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/assistant/engine/web_engine.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/chat/data/chat_transport_server.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';

import 'services.dart';

Future<Services> createServices() async {
  final sessions = SecureSessionStore();
  final api = ApiClient(sessions: sessions, cacheStore: MemCacheStore());
  // before anything can chat: the page's transport posts every turn to the server with this client
  useChatApi(api);
  final google = PlatformGoogleAuth();
  return Services.withPlatform(
    api: api,
    sessions: sessions,
    google: google,
    engine: WebEngine(settings: SettingsSyncRepository(api), api: api),
    store: null,
    updater: null,
    analytics: const NoAnalytics(),
  );
}