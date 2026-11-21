import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yui_companion/app/app_cubit.dart';
import 'package:yui_companion/features/assistant/engine/engine.dart';
import 'package:yui_companion/features/auth/data/auth_repository.dart';
import 'package:yui_companion/features/auth/data/profile.dart';
import 'package:yui_companion/features/notes/data/notes_repository.dart';
import 'package:yui_companion/features/settings/data/settings_sync_repository.dart';
import 'package:yui_companion/features/todo/data/todo_repository.dart';

class MockAuth extends Mock implements AuthRepository {}

class MockSettings extends Mock implements SettingsSyncRepository {}

class MockTodo extends Mock implements TodoRepository {}

class MockNotes extends Mock implements NotesRepository {}

class MockEngine extends Mock implements Engine {}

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
  late MockNotes notes;
  late MockEngine engine;
  var started = false;

  AppCubit build({bool onboarded = false, Map<String, Object?>? synced, List<String> missing = const []}) {
    when(() => settings.pull()).thenAnswer((_) async => synced);
    when(() => engine.setupSteps).thenReturn(missing);
    return AppCubit(auth: auth, settings: settings, todo: todo, notes: notes, engine: engine, onboarding: MemFlag(onboarded), syncHold: Duration.zero);
  }

  setUp(() {
    auth = MockAuth();
    settings = MockSettings();
    todo = MockTodo();
    notes = MockNotes();
    engine = MockEngine();
    started = false;
    when(() => auth.profile()).thenAnswer((_) async => const Profile('Donny', 'd@x', null));
    when(() => auth.signOut()).thenAnswer((_) async {});
    when(() => todo.prefetch()).thenAnswer((_) async {});
    when(() => notes.prefetch()).thenAnswer((_) async {});
    when(() => engine.started).thenAnswer((_) => started);
    when(() => engine.refreshPermissions()).thenAnswer((_) async {});
    when(() => engine.start(any())).thenAnswer((_) async => started = true);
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
    expect(c.state.askPermissions, isFalse);
  });

  test('a later launch with permissions missing asks for them once', () async {
    when(() => auth.savedSession()).thenAnswer((_) async => 'tok');
    final c = build(onboarded: true, missing: ['Kontak']);
    await c.start();
    expect((c.state.phase, c.state.askPermissions), (AppPhase.ready, true));
    c.permissionsAsked();
    expect(c.state.askPermissions, isFalse);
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
}
