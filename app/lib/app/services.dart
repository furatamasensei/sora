// The composition root: every long-lived object is made here once and handed down (constructor injection, or the
// widget tree's providers), so nothing reaches for a global.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:path_provider/path_provider.dart';

import '../src/bindings/bindings.dart';
import '../core/analytics.dart';
import '../core/network/api_client.dart';
import '../core/storage/session_store.dart';
import '../features/agenda/data/agenda_repository.dart';
import '../features/assistant/engine/desktop_engine.dart';
import '../features/assistant/engine/engine.dart';
import '../features/assistant/engine/phone_engine.dart';
import '../features/assistant/phone_tools/phone_tools.dart';
import '../features/automations/data/automations_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/data/google_auth.dart';
import '../features/byok/data/byok_repository.dart';
import '../features/calendar/data/calendar_repository.dart';
import '../features/integrations/data/integrations_repository.dart';
import '../features/memory/data/memory_repository.dart';
import '../features/chat/data/sessions_repository.dart';
import '../features/finance/data/finance_repository.dart';
import '../features/notes/data/notes_repository.dart';
import '../features/referral/data/referral_repository.dart';
import '../features/settings/data/settings_sync_repository.dart';
import '../features/subscription/data/play_store.dart';
import '../features/subscription/data/subscription_repository.dart';
import '../features/todo/data/todo_repository.dart';
import '../features/update/app_updater.dart';
import '../features/viewer/sheet/sheet_repository.dart';

class Services {
  Services._({
    required this.api,
    required this.auth,
    required this.calendar,
    required this.integrations,
    required this.settings,
    required this.todo,
    required this.automations,
    required this.agenda,
    required this.notes,
    required this.referral,
    required this.memory,
    required this.byok,
    required this.finance,
    required this.sessions,
    required this.sheets,
    required this.engine,
    required this.subscription,
    required this.store,
    required this.updater,
    required this.analytics,
  });

  static Future<Services> create() async {
    final cacheDir = '${(await getApplicationSupportDirectory()).path}/http_cache';
    const sessions = SecureSessionStore();
    final api = ApiClient(sessions: sessions, cacheStore: FileCacheStore(cacheDir));
    final google = PlatformGoogleAuth();
    final calendar = CalendarRepository(api: api, google: google);
    final integrations = IntegrationsRepository(api: api, google: google);
    final settings = SettingsSyncRepository(api);
    final subscription = SubscriptionRepository(api, sessions);
    return Services._(
      api: api,
      auth: AuthRepository(api: api, sessions: sessions, google: google),
      calendar: calendar,
      integrations: integrations,
      settings: settings,
      automations: AutomationsRepository(api),
      todo: TodoRepository(api)
        ..followSora(ChatEvent.rustSignalStream.map((p) => (kind: p.message.kind, text: p.message.text))),
      agenda: AgendaRepository(api)
        ..followSora(ChatEvent.rustSignalStream.map((p) => (kind: p.message.kind, text: p.message.text))),
      notes: NotesRepository(api),
      referral: ReferralRepository(api),
      memory: MemoryRepository(api),
      byok: ByokRepository(api, subscription: subscription),
      finance: FinanceRepository(api)
        ..followSora(ChatEvent.rustSignalStream.map((p) => (kind: p.message.kind, text: p.message.text))),
      sessions: SessionsRepository(api),
      sheets: SheetRepository(api),
      // the platform under the shared UI: Sora on the phone, or the hub on a computer
      engine: Platform.isAndroid
          ? PhoneEngine(
              settings: settings,
              calendar: calendar,
              tools: PhoneTools.all(dio: Dio()),
            )
          : DesktopEngine(settings: settings),
      subscription: subscription,
      // Play Billing on Android; a computer has no store (bought on the phone)
      store: Platform.isAndroid ? PlayStore() : null,
      // newer versions come from Play; a computer has no release channel yet
      updater: Platform.isAndroid ? const PlayUpdater() : null,
      analytics: FirebaseAnalyticsSink.forPlatform(),
    );
  }

  final ApiClient api;
  final AuthRepository auth;
  final CalendarRepository calendar;
  final IntegrationsRepository integrations;
  final SettingsSyncRepository settings;
  final TodoRepository todo;
  final AutomationsRepository automations;
  final AgendaRepository agenda;
  final NotesRepository notes;
  final ReferralRepository referral;
  final MemoryRepository memory;
  final ByokRepository byok;
  final FinanceRepository finance;
  final SessionsRepository sessions;
  final SheetRepository sheets;
  final Engine engine;
  final SubscriptionRepository subscription;
  final SubscriptionStore? store;
  final AppUpdater? updater;
  final Analytics analytics;
}
