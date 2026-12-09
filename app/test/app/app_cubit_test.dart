import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/auth/data/auth_repository.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/automations/data/automations_repository.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../support/recording_analytics.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

class MockAuth extends Mock implements AuthRepository {}

class MockSettings extends Mock implements SettingsSyncRepository {}

class MockTodo extends Mock implements TodoRepository {}

class MockAgenda extends Mock implements AgendaRepository {}

class MockAutomations extends Mock implements AutomationsRepository {}

class MockNotes extends Mock implements NotesRepository {}

class MockEngine extends Mock implements Engine {}

class MockSubscription extends Mock implements SubscriptionRepository {
  // a locked account prefetches the subscribe page's options: none here
  @override
  Future<PaymentOptions?> payments({bool force = false}) async => null;

  // sign-in warms the plans page's caches; nothing to warm here
  @override
  Future<void> prefetch() async {}
}

class MemFlag implements OnboardingFlag {
  MemFlag(this._done);
  bool _done;
  @override
  Future<bool> get done async => _done;
  @override
  Future<void> setDone() async => _done = true;
}

void main() {
  late MockAuth auth;
  late MockSettings settings;
  late MockTodo todo;
  late MockAgenda agenda;
  late MockAutomations automations;
  late MockNotes notes;
  late MockEngine engine;
  var started = false;

  AppCubit build({
    bool onboarded = false,
    Map<String, Object?>? synced,
    List<String> missing = const [],
    List<String> missingRequired = const [],
    SubscriptionRepository? subscription,
    RecordingAnalytics? analytics,
    Duration refreshStagger = Duration.zero,
    Duration refreshCooldown = Duration.zero,
    DateTime Function()? clock,
  }) {
    when(() => settings.pull()).thenAnswer((_) async => synced);
    when(() => engine.setupSteps).thenReturn(missing);
    when(() => engine.missingRequiredPermissions).thenReturn(missingRequired);
    return AppCubit(
      auth: auth,
      settings: settings,
      todo: todo,
      automations: automations,
      agenda: agenda,
      notes: notes,
      engine: engine,
      onboarding: MemFlag(onboarded),
      syncHold: Duration.zero,
      refreshStagger: refreshStagger,
      refreshCooldown: refreshCooldown,
      clock: clock,
      subscription: subscription,
      analytics: analytics ?? RecordingAnalytics(),
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({}); // start() reads the saved model choice
    auth = MockAuth();
    settings = MockSettings();
    todo = MockTodo();
    agenda = MockAgenda();
    automations = MockAutomations();
    notes = MockNotes();
    engine = MockEngine();
    started = false;
    when(() => auth.profile()).thenAnswer((_) async => const Profile('Rina', 'd@x', null));
    when(() => auth.signOut()).thenAnswer((_) async {});
    when(() => todo.prefetch()).thenAnswer((_) async {});
    when(() => todo.fetch()).thenAnswer((_) async => null);
    when(() => agenda.prefetch()).thenAnswer((_) async {});
    when(() => agenda.fetch()).thenAnswer((_) async => null);
    when(() => automations.prefetch()).thenAnswer((_) async {});
    when(() => automations.load()).thenAnswer((_) async => null);
    when(() => notes.prefetch()).thenAnswer((_) async {});
    when(() => notes.fetch()).thenAnswer((_) async => null);
    when(() => engine.started).thenAnswer((_) => started);
    when(() => engine.refreshPermissions()).thenAnswer((_) async {});
    when(() => engine.start(any())).thenAnswer((_) async => started = true);
  });

  test('sign-in, subscription state and quota reach analytics as traits, never the account', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final sub = MockSubscription();
    final seen = RecordingAnalytics();
    when(() => sub.quota()).thenAnswer((_) async => const Quota(active: false, percent: 0));
    final c = build(onboarded: true, subscription: sub, analytics: seen);
    await c.start();
    expect(seen.users, {'platform': platformName, 'subscribed': 'no'});
    when(() => sub.quota()).thenAnswer((_) async => Quota(active: true, percent: 83, reset: DateTime(2026, 12, 31)));
    await c.subscribed();
    expect(seen.users, {'platform': platformName, 'subscribed': 'yes', 'quota_used': '80-99'});
    await c.signedIn('tok2');
    expect(seen.events, contains('login'));
  });

  test('finishing onboarding reaches analytics', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final seen = RecordingAnalytics();
    final c = build(analytics: seen);
    await c.start();
    await c.finishOnboarding();
    expect(seen.events, contains('onboarding_complete'));
  });

  test('an account without a subscription stops at the subscribe screen until it buys', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final sub = MockSubscription();
    when(() => sub.quota()).thenAnswer((_) async => const Quota(active: false, percent: 0));
    final c = build(onboarded: true, subscription: sub);
    await c.start();
    expect(c.state.phase, AppPhase.subscribe);
    verifyNever(() => engine.start(any()));
    when(() => sub.quota()).thenAnswer((_) async => const Quota(active: true, percent: 0));
    await c.subscribed();
    expect(c.state.phase, AppPhase.ready);
    verify(() => engine.start('tok')).called(1);
  });

  test('the server unreachable at launch: the app opens (offline), the server still guards every call', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final sub = MockSubscription();
    when(() => sub.quota()).thenAnswer((_) async => null);
    final c = build(onboarded: true, subscription: sub);
    await c.start();
    expect(c.state.phase, AppPhase.ready);
  });

  test('a subscription that ends while the app runs: back to the subscribe screen', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final sub = MockSubscription();
    when(() => sub.quota()).thenAnswer((_) async => const Quota(active: true, percent: 10));
    final c = build(onboarded: true, subscription: sub);
    await c.start();
    c.unsubscribed();
    expect(c.state.phase, AppPhase.subscribe);
  });

  test('no saved session: the login page', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => null);
    final c = build();
    await c.start();
    expect(c.state.phase, AppPhase.signedOut);
  });

  test('first use without an account setup: onboarding, then Sora starts and data is prefetched', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build();
    await c.start();
    expect(c.state.phase, AppPhase.onboarding);
    verify(() => engine.holdStart = true).called(1);
    verifyNever(() => engine.start(any()));
    await c.finishOnboarding();
    expect(c.state.phase, AppPhase.ready);
    verify(() => engine.start('tok')).called(1);
    verify(() => todo.prefetch()).called(1);
    verify(() => notes.prefetch()).called(1);
  });

  test('first use with a voiceprint on the account: synced, no onboarding', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build(synced: {'voiceprint': 'VP', 'speak': false});
    final phases = <AppPhase>[];
    c.stream.listen((s) => phases.add(s.phase));
    await c.start();
    expect(phases, containsAllInOrder([AppPhase.syncing, AppPhase.ready]));
    verify(() => engine.setVoiceprint('VP')).called(1);
    verify(() => engine.setSpeak(false)).called(1);
  });

  test('signing in with required permission missing: onboarding (permissions only)', () async {
    final c = build(synced: {'voiceprint': 'VP'}, missing: ['Mikrofon'], missingRequired: ['Mikrofon']);
    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.onboarding);
    expect(c.state.permissionsOnly, isTrue);
    verify(() => engine.holdStart = true).called(1);
  });

  test('signing in again after app reset with required permission missing: onboarding (permissions only)', () async {
    final c = build(onboarded: true, synced: {'voiceprint': 'VP'}, missing: ['Mikrofon'], missingRequired: ['Mikrofon']);
    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.onboarding);
    expect(c.state.permissionsOnly, isTrue);
  });

  test('signing in with only skippable permission missing: straight home', () async {
    final c = build(onboarded: true, synced: {'voiceprint': 'VP'}, missing: ['Kontak']);
    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.ready);
  });

  test('signing in with every permission granted and a voiceprint: straight home', () async {
    final c = build(synced: {'voiceprint': 'VP'});
    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.ready);
  });

  test('first use without a voiceprint: onboarding', () async {
    final c = build(missing: ['Mikrofon']);
    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.onboarding);
  });

  test('a later launch with permissions missing: straight home (asked where used)', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build(onboarded: true, missing: ['Kontak']);
    await c.start();
    expect(c.state.phase, AppPhase.ready);
  });

  test('signing in again while Sora runs hands it the new session', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build(onboarded: true);
    await c.start();
    await c.signOut();
    expect((c.state.phase, c.state.session), (AppPhase.signedOut, null));
    verify(() => todo.forget()).called(1);
    await c.signedIn('tok2');
    verify(() => engine.session('tok2')).called(1);
    expect(c.state.phase, AppPhase.ready);
  });

  test('a refused session signs in again from the Google account on the phone (no login page)', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    when(() => auth.renewSession()).thenAnswer((_) async => 'tok2');
    final c = build(onboarded: true);
    await c.start();
    await c.sessionRefused();
    expect((c.state.phase, c.state.session), (AppPhase.ready, 'tok2'));
    verify(() => engine.session('tok2')).called(1);
    verifyNever(() => auth.signOut());
    verifyNever(() => todo.forget());
  });

  test('no silent Google sign-in (a computer): the login page, as before', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    when(() => auth.renewSession()).thenAnswer((_) async => null);
    final c = build(onboarded: true);
    await c.start();
    await c.sessionRefused();
    expect(c.state.phase, AppPhase.signedOut);
    verify(() => auth.signOut()).called(1);
  });

  test('calls agenda.prefetch() on sign-in and agenda.forget() on signOut()', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => null);
    final c = build(onboarded: true);
    await c.start();
    expect(c.state.phase, AppPhase.signedOut);
    verifyNever(() => agenda.prefetch());

    await c.signedIn('tok');
    expect(c.state.phase, AppPhase.ready);
    verify(() => agenda.prefetch()).called(1);

    await c.signOut();
    expect(c.state.phase, AppPhase.signedOut);
    verify(() => agenda.forget()).called(1);
    verify(() => automations.forget()).called(1);
  });

  test('prefetches automations on ready and refreshes only targeted or ready repos on refreshForLocation / refreshStale', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => null);
    final c = build(onboarded: true);
    await c.start();
    // while signedOut, neither refresh triggers any fetch
    c.refreshStale();
    c.refreshForLocation('/automations');
    verifyNever(() => automations.load());
    verifyNever(() => notes.fetch());

    await c.signedIn('tok');
    verify(() => automations.prefetch()).called(1);

    c.refreshForLocation('/automations');
    verify(() => automations.load()).called(1);
    verifyNever(() => notes.fetch());

    c.refreshForLocation('/notes');
    verify(() => notes.fetch()).called(1);

    c.refreshStale();
    verify(() => todo.fetch()).called(1);
    verify(() => agenda.fetch()).called(1);
    verify(() => automations.load()).called(1);
    verify(() => notes.fetch()).called(1);
  });

  test('refreshStale throttles rapid resumes and staggers background batches', () async {
    var now = DateTime(2026, 12, 9, 1, 0, 0);
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build(
      onboarded: true,
      refreshStagger: const Duration(milliseconds: 10),
      refreshCooldown: const Duration(seconds: 30),
      clock: () => now,
    );
    addTearDown(c.close);
    await c.start();

    c.refreshStale();
    // immediate onResume right after launch is suppressed by the startup cooldown
    verifyNever(() => todo.fetch());

    now = now.add(const Duration(seconds: 31));
    c.refreshStale();
    // batch 0 runs immediately, later batches (automations) are deferred
    verify(() => todo.fetch()).called(1);
    verifyNever(() => automations.load());

    // rapid second resume within 30s cooldown is ignored
    now = now.add(const Duration(seconds: 5));
    c.refreshStale();
    verifyNever(() => todo.fetch());

    await Future<void>.delayed(const Duration(milliseconds: 80));
    verify(() => automations.load()).called(1);

    // after 30s cooldown, refreshStale runs again
    now = now.add(const Duration(seconds: 31));
    c.refreshStale();
    verify(() => todo.fetch()).called(1);
  });

  test('onboarded returning user with active cached quota reaches ready immediately without waiting on network', () async {
    when(() => engine.missingRequiredPermissions).thenReturn(const []);
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final sub = MockSubscription();
    final netQuota = Completer<Quota?>();
    final netSettings = Completer<Map<String, Object?>?>();
    when(() => sub.cachedQuota()).thenAnswer((_) async => const Quota(active: true, percent: 12));
    when(() => sub.quota()).thenAnswer((_) => netQuota.future);
    when(() => settings.pull()).thenAnswer((_) => netSettings.future);
    final c = AppCubit(
      auth: auth,
      settings: settings,
      todo: todo,
      automations: automations,
      agenda: agenda,
      notes: notes,
      engine: engine,
      onboarding: MemFlag(true),
      syncHold: Duration.zero,
      refreshStagger: Duration.zero,
      refreshCooldown: Duration.zero,
      subscription: sub,
      analytics: RecordingAnalytics(),
    );
    addTearDown(c.close);

    // reaches ready even while both network calls are still pending
    await c.start();
    expect(c.state.phase, AppPhase.ready);
    verify(() => engine.start('tok')).called(1);

    // background quota + settings land afterwards; an expired plan still redirects to subscribe
    netSettings.complete({'voiceprint': 'VP', 'speak': false});
    netQuota.complete(const Quota(active: false, percent: 100));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(c.state.phase, AppPhase.subscribe);
  });
}
