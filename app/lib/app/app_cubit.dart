// The app's flow on every device: sign-in, the account's settings, first-use onboarding, then Sora. The router follows
// `phase`; nothing else decides which top-level screen shows.
import 'dart:async';

import '../core/network/api_client.dart';
import '../core/platform.dart';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/analytics.dart';
import '../core/model_choice.dart';
import '../features/agenda/data/agenda_repository.dart';
import '../features/assistant/engine/engine.dart';
import '../features/automations/data/automations_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/data/profile.dart';
import '../features/byok/data/byok_repository.dart';
import '../features/calendar/data/calendar_repository.dart';
import '../features/chat/data/sessions_repository.dart';
import '../features/finance/data/finance_repository.dart';
import '../features/integrations/data/integrations_repository.dart';
import '../features/memory/data/memory_repository.dart';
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
  const AppState({
    this.phase = AppPhase.starting,
    this.session,
    this.profile,
    this.askPermissions = false,
    this.permissionsOnly = false,
  });
  final AppPhase phase;

  /// The signed-in session token (account calls go through the Sorarin server with it).
  final String? session;
  final Profile? profile;

  /// A later launch with permissions still missing: home opens the permissions page once.
  final bool askPermissions;

  /// Onboarding for an account already set up (it has a voiceprint): only the missing permissions.
  final bool permissionsOnly;

  AppState copyWith({
    AppPhase? phase,
    String? Function()? session,
    Profile? Function()? profile,
    bool? askPermissions,
    bool? permissionsOnly,
  }) => AppState(
    phase: phase ?? this.phase,
    session: session != null ? session() : this.session,
    profile: profile != null ? profile() : this.profile,
    askPermissions: askPermissions ?? this.askPermissions,
    permissionsOnly: permissionsOnly ?? this.permissionsOnly,
  );

  @override
  List<Object?> get props => [phase, session, profile, askPermissions, permissionsOnly];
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
    this._calendar,
    this._integrations,
    this._sessions,
    this._subscription,
    this._analytics = const NoAnalytics(),
    this._onboarding = const PrefsOnboardingFlag(),
    this.syncHold = const Duration(milliseconds: 900),
  }) : super(const AppState());

  final AuthRepository _auth;
  final SettingsSyncRepository _settings;
  final TodoRepository _todo;
  final AutomationsRepository? _automations;
  final AgendaRepository? _agenda;
  final NotesRepository _notes;
  final MemoryRepository? _memory;
  final ByokRepository? _byok;
  final FinanceRepository? _finance;
  final CalendarRepository? _calendar;
  final IntegrationsRepository? _integrations;
  final SessionsRepository? _sessions;
  final SubscriptionRepository? _subscription;
  final Analytics _analytics;
  final Engine _engine;
  final OnboardingFlag _onboarding;

  /// How long the sync screen stays at least: applying the account is often instant, a blink reads as a glitch.
  final Duration syncHold;
  Map<String, Object?>? _synced;

  Future<void> start() async {
    // before the engine starts, so this device's model goes into its config
    await loadModelChoice();
    final t = await _auth.savedSession();
    if (t == null) return emit(state.copyWith(phase: AppPhase.signedOut, session: () => null));
    await _signedIn(t);
  }

  /// The login page got a session.
  Future<void> signedIn(String token) {
    _analytics.event('login');
    return _signedIn(token, login: true);
  }

  /// [login]: the login page, not a launch with a saved session. A login with permissions missing goes through
  /// onboarding for them; a launch opens the permissions page once instead.
  Future<void> _signedIn(String token, {bool login = false}) async {
    emit(state.copyWith(session: () => token));
    unawaited(_auth.profile().then((p) => isClosed ? null : emit(state.copyWith(profile: () => p))));
    // no reply (offline) opens the app: nothing is lost, Free works and a past-due account is refused by the server
    final quota = await _subscription?.quota();
    _analytics.user('platform', platformName);
    if (quota != null) {
      _analytics.user('subscribed', quota.active ? 'yes' : 'no');
      if (quota.reset != null) _analytics.user('quota_used', quotaBand(quota.percent));
    }
    // Free is a plan: only a past-due account is sent to the plans page, and either way its prices are read first
    unawaited(_subscription?.payments() ?? Future.value(null));
    if (quota?.active == false) return emit(state.copyWith(phase: AppPhase.subscribe));
    if (_engine.started) {
      // signed in again while Sora runs: just the new session for every AI call
      _engine.session(token);
      return _ready(askPermissions: false);
    }
    await _engine.refreshPermissions();
    final first = !await _onboarding.done;
    if (first) emit(state.copyWith(phase: AppPhase.syncing));
    // set up on another device already: its voiceprint is used here, no recording again
    _synced = await _settings.pull();
    final vp = _synced?['voiceprint'];
    final inherited = vp is String && vp.isNotEmpty;
    if (inherited) _engine.setVoiceprint(vp);
    if ((first && !inherited) || (login && _engine.setupSteps.isNotEmpty)) {
      _engine.holdStart = true;
      return emit(state.copyWith(phase: AppPhase.onboarding, permissionsOnly: inherited));
    }
    if (first) await Future<void>.delayed(syncHold);
    await _ready(askPermissions: !first && _engine.setupSteps.isNotEmpty);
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
    await _ready(askPermissions: false);
  }

  /// Home opened the permissions page.
  void permissionsAsked() => emit(state.copyWith(askPermissions: false));

  Future<void> _ready({required bool askPermissions}) async {
    await _onboarding.setDone();
    if (isClosed) return;
    emit(state.copyWith(phase: AppPhase.ready, askPermissions: askPermissions));
    // data ready before its page opens
    unawaited(_todo.prefetch());
    unawaited(_automations?.prefetch());
    unawaited(_agenda?.prefetch());
    unawaited(_notes.prefetch());
    unawaited(_memory?.prefetch());
    unawaited(_byok?.prefetch());
    unawaited(_finance?.prefetch());
    unawaited(_integrations?.prefetch());
    unawaited(_calendar?.connected());
    final t = state.session;
    if (t != null && !_engine.started) await _engine.start(t);
    final speak = _synced?['speak'];
    if (speak is bool) _engine.setSpeak(speak);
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

  Future<void> signOut() async {
    if (state.phase == AppPhase.signedOut) return;
    await _auth.signOut();
    _todo.forget();
    _agenda?.forget();
    _notes.forget();
    _memory?.forget();
    _byok?.forget();
    _finance?.forget();
    _integrations?.forget();
    _sessions?.forget();
    _calendar?.known = null;
    if (!isClosed) emit(state.copyWith(phase: AppPhase.signedOut, session: () => null, profile: () => null));
  }
}
