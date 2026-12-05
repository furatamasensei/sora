// A phone's or a computer's parts: the disk cache, Rust behind the engine, Play, and the store that ships updates.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:path_provider/path_provider.dart';

import 'package:sora/core/analytics.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/features/assistant/engine/device_tools.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart';
import 'package:sora/features/assistant/phone_tools/phone_tools.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/chat/data/chat_transport_server.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:sora/features/subscription/data/play_store.dart';
import 'package:sora/features/update/play_updater_platform.dart';

import 'services.dart';

Future<Services> createServices() async {
  final cacheDir = '${(await getApplicationSupportDirectory()).path}/http_cache';
  const sessions = SecureSessionStore();
  final api = ApiClient(sessions: sessions, cacheStore: FileCacheStore(cacheDir));
  final google = PlatformGoogleAuth();
  final settings = SettingsSyncRepository(api);
  late final PhoneEngine phone;
  final Engine engine;
  if (Platform.isAndroid) {
    // late-bound: the tools ask the engine that holds them for permissions
    final tools = PhoneTools.all(dio: Dio(), gate: (keys) => phone.ensure(keys));
    phone = PhoneEngine(settings: settings, calendar: CalendarRepository(api: api, google: google), tools: tools);
    engine = phone;
    // the chat's turns ask this phone for alarms, calls, messages, music; voice mode asks for its Live ticket
    useChatApi(api, devices: DeviceTools.phone(tools));
  } else {
    useChatApi(api);
    engine = DesktopEngine(settings: settings);
  }
  return Services.withPlatform(
    api: api,
    sessions: sessions,
    google: google,
    engine: engine,
    store: Platform.isAndroid ? PlayStore() : null,
    updater: Platform.isAndroid ? const PlayUpdater() : null,
    analytics: FirebaseAnalyticsSink.forPlatform(),
  );
}