// The composition root: every long-lived object is made here once and handed down (constructor injection, or the
// widget tree's providers), so nothing reaches for a global. Only the parts a device alone can make (its cache, its
// engine, its store) come from the platform file; the rest is wired here, the same on every platform.
import 'dart:async';

import '../core/analytics.dart';
import '../core/network/api_client.dart';
import '../core/storage/session_store.dart';
import '../features/agenda/data/agenda_repository.dart';
import '../features/assistant/engine/engine.dart';
import '../features/automations/data/automations_repository.dart';
import '../features/byok/data/byok_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/data/google_auth.dart';
import '../features/calendar/data/calendar_repository.dart';
import '../features/chat/data/chat_transport.dart';
import '../features/finance/data/finance_repository.dart';
import '../features/integrations/data/connectors_repository.dart';
import '../features/integrations/data/integrations_repository.dart';
import '../features/library/data/library_repository.dart';
import '../features/meds/data/meds_repository.dart';
import '../features/memory/data/memory_repository.dart';
import '../features/chat/data/sessions_repository.dart';
import '../features/notes/data/notes_repository.dart';
import '../features/referral/data/referral_repository.dart';
import '../features/settings/data/settings_sync_repository.dart';
import '../features/subscription/data/play_store.dart';
import '../features/subscription/data/subscription_repository.dart';
import '../features/todo/data/todo_repository.dart';
import '../features/update/app_updater.dart';
import '../features/viewer/sheet/sheet_repository.dart';
import 'services_platform.dart';

class Services {
  Services._({
    required this.api,
    required this.auth,
    required this.calendar,
    required this.integrations,
    required this.connectors,
    required this.settings,
    required this.todo,
    required this.automations,
    required this.agenda,
    required this.notes,
    required this.library,
    required this.memory,
    required this.finance,
    required this.meds,
    required this.sessions,
    required this.referral,
    required this.byok,
    required this.sheets,
    required this.engine,
    required this.subscription,
    required this.store,
    required this.updater,
    required this.analytics,
  });

  /// Everything a page needs over one client, one engine and one Google sign-in; the platform's own file supplies
  /// those (a disk cache and Rust on a device, memory and the server's turn in a browser).
  factory Services.withPlatform({
    required ApiClient api,
    required SessionStore sessions,
    required GoogleAuth google,
    required Engine engine,
    required SubscriptionStore? store,
    required AppUpdater? updater,
    required Analytics analytics,
  }) {
    final events = soraChanges(chatTransport.events.map((e) => (kind: e.kind, text: e.text))).asBroadcastStream();
    final calendar = CalendarRepository(api: api, google: google);
    final integrations = IntegrationsRepository(api: api, google: google);
    final connectors = ConnectorsRepository(api);
    final settings = SettingsSyncRepository(api);
    final todo = TodoRepository(api)..followSora(events);
    final agenda = AgendaRepository(api)..followSora(events);
    final finance = FinanceRepository(api)..followSora(events);
    final meds = MedsRepository(api)..followSora(events);
    final notes = NotesRepository(api)..followSora(events);
    final automations = AutomationsRepository(api)..followSora(events);
    final library = LibraryRepository(api)..followSora(events);
    final memory = MemoryRepository(api)..followSora(events);
    final sessionsRepo = SessionsRepository(api)..followSora(events);
    // the drawer lists the last launch's conversations at once instead of waiting for the server
    unawaited(sessionsRepo.restore());
    final subscription = SubscriptionRepository(api, sessions);
    return Services._(
      api: api,
      auth: AuthRepository(api: api, sessions: sessions, google: google),
      calendar: calendar,
      integrations: integrations,
      connectors: connectors,
      settings: settings,
      automations: automations,
      todo: todo,
      agenda: agenda,
      notes: notes,
      library: library,
      memory: memory,
      finance: finance,
      meds: meds,
      referral: ReferralRepository(api),
      byok: ByokRepository(api, subscription: subscription),
      sessions: sessionsRepo,
      sheets: SheetRepository(api),
      engine: engine,
      subscription: subscription,
      store: store,
      updater: updater,
      analytics: analytics,
    );
  }

  static Future<Services> create() => createServices();

  final ApiClient api;
  final AuthRepository auth;
  final CalendarRepository calendar;
  final IntegrationsRepository integrations;
  final ConnectorsRepository connectors;
  final SettingsSyncRepository settings;
  final TodoRepository todo;
  final AutomationsRepository automations;
  final AgendaRepository agenda;
  final NotesRepository notes;
  final LibraryRepository library;
  final MemoryRepository memory;
  final FinanceRepository finance;
  final MedsRepository meds;
  final ReferralRepository referral;
  final ByokRepository byok;
  final SessionsRepository sessions;
  final SheetRepository sheets;
  final Engine engine;
  final SubscriptionRepository subscription;
  final SubscriptionStore? store;
  final AppUpdater? updater;
  final Analytics analytics;
}
/// The server's chat stream only names a tool's work (`activity`); a page showing what that tool changed refetches
/// once the reply ends, so this adds a `changed` event per area the reply's tools touched.
Stream<({String kind, String text})> soraChanges(Stream<({String kind, String text})> events) async* {
  const areas = {
    'activity.calendar': 'agenda',
    'activity.lists': 'todo',
    'activity.finance': 'finance',
    'activity.debts': 'finance',
    'activity.notes': 'notes',
    'activity.meds': 'meds',
  };
  final touched = <String>{};
  await for (final e in events) {
    yield e;
    if (e.kind == 'activity') {
      final area = areas[e.text];
      if (area != null) touched.add(area);
    } else if (const {'done', 'spoken_done', 'stopped', 'failed'}.contains(e.kind)) {
      for (final area in touched) {
        yield (kind: 'changed', text: area);
      }
      touched.clear();
    }
  }
}
