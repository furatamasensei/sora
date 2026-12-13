// The app's flow on every device: sign-in, the account's settings, first-use onboarding, then Sora. The router follows
// `phase`; nothing else decides which top-level screen shows.
import 'dart:async';

import '../core/network/api_client.dart';
import '../core/platform.dart';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/analytics.dart';
import '../features/referral/data/referral_repository.dart';
import '../features/agenda/data/agenda_repository.dart';
import '../features/assistant/engine/engine.dart';
import '../features/automations/data/automations_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/data/profile.dart';
import '../features/byok/data/byok_repository.dart';
import '../features/calendar/data/calendar_repository.dart';
import '../features/chat/data/sessions_repository.dart';
import '../features/finance/data/finance_repository.dart';
import '../features/integrations/data/connectors_repository.dart';
import '../features/integrations/data/integrations_repository.dart';
import '../features/meds/data/meds_repository.dart';
import '../features/memory/data/memory_repository.dart';
import '../features/library/data/library_repository.dart';
import '../features/notes/data/notes_repository.dart';
import '../features/settings/data/settings_sync_repository.dart';
import '../features/subscription/data/subscription_repository.dart';
import '../features/todo/data/todo_repository.dart';

enum AppPhase {
  /// Reading the saved session.
  starting,
  signedOut,

  /// The account was already set up on another device: its settings are applied (no onboarding).
  syncing,

  /// Signed in, but the account's subscription is past due or refunded: only the plans screen reopens it.
  subscribe,
  onboarding,
  ready,
}

class AppState extends Equatable {
  const AppState({this.phase = AppPhase.starting, this.session, this.profile, this.permissionsOnly = false});
  final AppPhase phase;

  /// The signed-in session token (account calls go through the Sorarin server with it).
  final String? session;
  final Profile? profile;
  final bool permissionsOnly;

  AppState copyWith({AppPhase? phase, String? Function()? session, Profile? Function()? profile, bool? permissionsOnly}) => AppState(
    phase: phase ?? this.phase,
    session: session != null ? session() : this.session,
    profile: profile != null ? profile() : this.profile,
    permissionsOnly: permissionsOnly ?? this.permissionsOnly,
  );

  @override
  List<Object?> get props => [phase, session, profile, permissionsOnly];
}

/// The device kind analytics groups people by.
String get platformName => isWeb
    ? 'web'
    : isAndroid
    ? 'android'
    : 'desktop';

/// The share of the period's quota used, in the bands analytics reports (never the amount).
String quotaBand(int percent) => switch (percent) {
  < 50 => '0-49',
  < 80 => '50-79',
  < 100 => '80-99',
  _ => '100',
};

/// Whether onboarding is done on this device.
abstract interface class OnboardingFlag {
  Future<bool> get done;
  Future<void> setDone();
}

class PrefsOnboardingFlag implements OnboardingFlag {
  const PrefsOnboardingFlag();
  @override
  Future<bool> get done async => (await SharedPreferences.getInstance()).getBool('onboarded') == true;
  @override
  Future<void> setDone() async => (await SharedPreferences.getInstance()).setBool('onboarded', true);
}

class AppCubit extends Cubit<AppState> {
  AppCubit({
    required this._auth,
    required this._settings,
    required this._todo,
    this._automations,
    required this._notes,
    this._memory,
    this._byok,
    required this._engine,
    this._agenda,
    this._finance,
    this._meds,
    this._calendar,
    this._integrations,
    this._connectors,
    this._sessions,
    this._library,
    this._subscription,
    this._referral,
    this._analytics = const NoAnalytics(),
    this._onboarding = const PrefsOnboardingFlag(),
    this.syncHold = const Duration(milliseconds: 900),
    this.refreshStagger = const Duration(milliseconds: 150),
    this.refreshCooldown = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(const AppState());

  final AuthRepository _auth;
  final SettingsSyncRepository _settings;
  final TodoRepository _todo;
  final AutomationsRepository? _automations;
  final AgendaRepository? _agenda;
  final NotesRepository _notes;
  final MemoryRepository? _memory;
  final ByokRepository? _byok;
  final FinanceRepository? _finance;
  final MedsRepository? _meds;
  final CalendarRepository? _calendar;
  final IntegrationsRepository? _integrations;
  final ConnectorsRepository? _connectors;
  final SessionsRepository? _sessions;
  final LibraryRepository? _library;
  final SubscriptionRepository? _subscription;
  final ReferralRepository? _referral;
  final Analytics _analytics;
  final Engine _engine;
  final OnboardingFlag _onboarding;

  /// How long the sync screen stays at least: applying the account is often instant, a blink reads as a glitch.
  final Duration syncHold;

  /// Gap between background refresh batches on resume (avoids a 16-request burst on Windows alt-tab).
  final Duration refreshStagger;

  /// Minimum interval between resume refreshes so repeated alt-tabs stay silent.
  final Duration refreshCooldown;
  final DateTime Function() _clock;
  DateTime? _lastRefreshStale;
  final List<Timer> _refreshTimers = [];
  Map<String, Object?>? _synced;

  void _cancelRefreshTimers() {
    for (final t in _refreshTimers) {
      t.cancel();
    }
    _refreshTimers.clear();
  }

  Future<void> start() async {
    final t = await _auth.savedSession();
    if (t == null) return emit(state.copyWith(phase: AppPhase.signedOut, session: () => null));
    await _signedIn(t);
  }

  /// The login page got a session.
  Future<void> signedIn(String token) {
    _analytics.event('login');
    return _signedIn(token, login: true);
  }

  void _recordQuotaAnalytics(Quota? quota) {
    _analytics.user('platform', platformName);
    if (quota != null) {
      _analytics.user('subscribed', quota.active ? 'yes' : 'no');
      if (quota.reset != null) _analytics.user('quota_used', quotaBand(quota.percent));
    }
  }

  Future<Quota?> _readCachedQuota() async {
    try {
      return await _subscription?.cachedQuota();
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncRemoteAfterReady() async {
    final results = await Future.wait<Object?>([
      _subscription?.quota() ?? Future<Quota?>.value(null),
      _settings.pull(),
    ]);
    if (isClosed || state.phase == AppPhase.signedOut) return;
    final quota = results[0] as Quota?;
    _recordQuotaAnalytics(quota);
    if (quota?.active == false) {
      unsubscribed();
      return;
    }
    _synced = results[1] as Map<String, Object?>?;
    final vp = _synced?['voiceprint'];
    if (vp is String && vp.isNotEmpty) _engine.setVoiceprint(vp);
    final speak = _synced?['speak'];
    if (speak is bool) _engine.setSpeak(speak);
    final handsFree = _synced?['hands_free'];
    if (handsFree is bool) _engine.setHandsFree(handsFree);
  }

  Future<void> _signedIn(String token, {bool login = false}) async {
    emit(state.copyWith(session: () => token));
    unawaited(_auth.profile().then((p) => isClosed ? null : emit(state.copyWith(profile: () => p))));
    final first = !await _onboarding.done;
    // Returning onboarded users with an active cached quota open Home immediately (0 network awaits on /starting);
    // quota and settings still refresh in the background and redirect to /subscribe if the plan expired.
    final cachedQ = !first && !_engine.started ? await _readCachedQuota() : null;
    if (cachedQ?.active == true) {
      _recordQuotaAnalytics(cachedQ);
      unawaited(_subscription?.prefetch() ?? Future.value(null));
      await _engine.refreshPermissions();
      if (_engine.missingRequiredPermissions.isNotEmpty) {
        _engine.holdStart = true;
        return emit(state.copyWith(phase: AppPhase.onboarding, permissionsOnly: true));
      }
      await _ready();
      unawaited(_syncRemoteAfterReady());
      return;
    }
    // Cold / first-use / unsubscribed path: overlap /settings with /quota for onboarded users instead of serializing.
    final parallelPull = !first && !_engine.started ? _settings.pull() : null;
    // no reply (offline) opens the app: nothing is lost, Free works and a past-due account is refused by the server
    final quota = await _subscription?.quota();
    _recordQuotaAnalytics(quota);
    // Free is a plan: only a past-due account is sent to the plans page, and either way its prices are read first
    unawaited(_subscription?.prefetch() ?? Future.value(null));
    if (quota?.active == false) return emit(state.copyWith(phase: AppPhase.subscribe));
    if (_engine.started) {
      // signed in again while Sora runs: just the new session for every AI call
      _engine.session(token);
      await _engine.refreshPermissions();
      if (_engine.missingRequiredPermissions.isNotEmpty) {
        _engine.holdStart = true;
        return emit(state.copyWith(phase: AppPhase.onboarding, permissionsOnly: true));
      }
      return _ready();
    }
    await _engine.refreshPermissions();
    if (first) emit(state.copyWith(phase: AppPhase.syncing));
    // set up on another device already: its voiceprint is used here, no recording again
    _synced = await (parallelPull ?? _settings.pull());
    final vp = _synced?['voiceprint'];
    final inherited = vp is String && vp.isNotEmpty;
    if (inherited) _engine.setVoiceprint(vp);
    // first use here, or any required permission missing: run onboarding
    final missingRequired = _engine.missingRequiredPermissions.isNotEmpty;
    if ((first && !inherited) || missingRequired) {
      _engine.holdStart = true;
      return emit(state.copyWith(phase: AppPhase.onboarding, permissionsOnly: inherited || !first));
    }
    if (first) await Future<void>.delayed(syncHold);
    await _ready();
  }

  /// The subscribe screen's purchase went through: on to the app.
  Future<void> subscribed() async {
    final t = state.session;
    if (t != null) await _signedIn(t, login: true);
  }

  /// The server refused the account for having no active subscription.
  void unsubscribed() {
    if (state.phase != AppPhase.signedOut && state.phase != AppPhase.starting) emit(state.copyWith(phase: AppPhase.subscribe));
  }

  /// The last onboarding step's button.
  Future<void> finishOnboarding() async {
    _analytics.event('onboarding_complete');
    _engine.holdStart = false;
    await _ready();
  }

  void _runBatches(List<void Function()> batches) {
    _cancelRefreshTimers();
    if (refreshStagger == Duration.zero) {
      for (final run in batches) {
        run();
      }
      return;
    }
    batches.first();
    for (var i = 1; i < batches.length; i++) {
      final run = batches[i];
      _refreshTimers.add(
        Timer(refreshStagger * i, () {
          if (!isClosed && state.phase == AppPhase.ready) run();
        }),
      );
    }
  }

  Future<void> _ready() async {
    await _onboarding.setDone();
    if (isClosed) return;
    emit(state.copyWith(phase: AppPhase.ready));
    // suppress an immediate onResume burst right after launch on desktop focus
    _lastRefreshStale = _clock();
    // data ready before its page opens, staggered in small batches so startup stays smooth
    _runBatches([
      () {
        unawaited(_todo.prefetch());
        unawaited(_agenda?.prefetch());
        unawaited(_notes.prefetch());
        unawaited(_sessions?.page(archived: true) ?? Future.value(null));
      },
      () {
        unawaited(_finance?.prefetch());
        unawaited(_meds?.prefetch());
        unawaited(_calendar?.connected());
      },
      () {
        unawaited(_library?.prefetch() ?? Future.value(null));
        unawaited(_automations?.prefetch());
      },
      () {
        unawaited(_integrations?.prefetch());
        unawaited(_connectors?.prefetch());
      },
      () {
        unawaited(_memory?.prefetch());
        unawaited(_byok?.prefetch());
        unawaited(_referral?.prefetch());
      },
    ]);
    final t = state.session;
    if (t != null && !_engine.started) await _engine.start(t);
    final speak = _synced?['speak'];
    if (speak is bool) _engine.setSpeak(speak);
    final handsFree = _synced?['hands_free'];
    if (handsFree is bool) _engine.setHandsFree(handsFree);
  }

  bool _renewing = false;

  /// The server refused the session token (every old one after a server update): the Google account already on the
  /// phone signs in again with no UI, so nobody types anything. A computer (no Google Sign-In plugin) has no account
  /// to reuse and goes to the login page as before.
  Future<void> sessionRefused() async {
    if (state.phase == AppPhase.signedOut || _renewing) return;
    _renewing = true;
    try {
      final t = await _auth.renewSession();
      if (t == null) {
        await signOut();
      } else if (!isClosed) {
        await _signedIn(t);
      }
    } finally {
      _renewing = false;
    }
  }

  /// The session is gone (signed out, or refused by the server): back to the login page.
  /// Deletes the account on the server, then signs out here; a refusal comes back untouched.
  Future<ApiResponse> deleteAccount() async {
    final r = await _auth.deleteAccount();
    if (r.ok) await signOut();
    return r;
  }

  /// Silently refreshes repositories whose cached GETs are older than the freshness TTL (called on app resume).
  /// Throttled by [refreshCooldown] and staggered in small batches to prevent a burst on desktop focus changes.
  void refreshStale() {
    if (isClosed || state.phase != AppPhase.ready) return;
    final now = _clock();
    if (_lastRefreshStale != null) {
      final elapsed = now.difference(_lastRefreshStale!);
      if (!elapsed.isNegative && elapsed < refreshCooldown) return;
    }
    _lastRefreshStale = now;
    _runBatches([
      () {
        unawaited(_sessions?.page() ?? Future.value(null));
        unawaited(_todo.fetch());
        unawaited(_agenda?.fetch() ?? Future.value(null));
        unawaited(_notes.fetch());
      },
      () {
        unawaited(_finance?.fetch() ?? Future.value(null));
        unawaited(_meds?.fetch() ?? Future.value(null));
        unawaited(_calendar?.connected() ?? Future.value(null));
        unawaited(_subscription?.quota() ?? Future.value(null));
      },
      () {
        unawaited(_library?.page() ?? Future.value(null));
        unawaited(_library?.decks() ?? Future.value(null));
        unawaited(_sessions?.page(archived: true) ?? Future.value(null));
      },
      () {
        unawaited(_automations?.load() ?? Future.value(null));
        unawaited(_integrations?.load() ?? Future.value(null));
        unawaited(_connectors?.list().catchError((_) => const <Connector>[]) ?? Future.value(null));
      },
      () {
        unawaited(_memory?.fetch() ?? Future.value(null));
        unawaited(_byok?.fetch() ?? Future.value(null));
        unawaited(_subscription?.payments() ?? Future.value(null));
      },
    ]);
  }

  /// Silently refreshes only the repository backing [location] when switching to a kept-alive sidebar branch.
  /// Fresh endpoints (< 60 s) resolve in-memory with zero network calls.
  void refreshForLocation(String location) {
    if (isClosed || state.phase != AppPhase.ready) return;
    switch (location) {
      case '/':
        unawaited(_sessions?.page() ?? Future.value(null));
      case '/agenda':
        unawaited(_agenda?.fetch() ?? Future.value(null));
        unawaited(_todo.fetch());
        unawaited(_calendar?.connected() ?? Future.value(null));
      case '/todo':
        unawaited(_todo.fetch());
      case '/notes':
        unawaited(_notes.fetch());
      case '/finance':
        unawaited(_finance?.fetch() ?? Future.value(null));
      case '/meds':
        unawaited(_meds?.fetch() ?? Future.value(null));
      case '/library':
        unawaited(_library?.page() ?? Future.value(null));
        unawaited(_library?.decks() ?? Future.value(null));
      case '/integrations':
        unawaited(_integrations?.load() ?? Future.value(null));
        unawaited(_connectors?.list().catchError((_) => const <Connector>[]) ?? Future.value(null));
      case '/automations':
        unawaited(_automations?.load() ?? Future.value(null));
      case '/archive':
        unawaited(_sessions?.page(archived: true) ?? Future.value(null));
      case '/profile' || '/settings':
        unawaited(_subscription?.quota() ?? Future.value(null));
        unawaited(_subscription?.payments() ?? Future.value(null));
    }
  }

  Future<void> signOut() async {
    if (state.phase == AppPhase.signedOut) return;
    _lastRefreshStale = null;
    _cancelRefreshTimers();
    await _auth.signOut();
    _todo.forget();
    _automations?.forget();
    _agenda?.forget();
    _notes.forget();
    _memory?.forget();
    _byok?.forget();
    _finance?.forget();
    _meds?.forget();
    _integrations?.forget();
    _connectors?.forget();
    _sessions?.forget();
    _library?.forget();
    _referral?.forget();
    _subscription?.forget();
    _calendar?.known = null;
    if (!isClosed) emit(state.copyWith(phase: AppPhase.signedOut, session: () => null, profile: () => null));
  }

  @override
  Future<void> close() {
    _cancelRefreshTimers();
    return super.close();
  }
}
