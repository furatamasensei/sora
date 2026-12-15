import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/core/config.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/auth/data/auth_repository.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/auth/data/session_token.dart';

import '../../support/fake_server.dart';

/// A computer: no Google Sign-In plugin.
class NoGoogle implements GoogleAuth {
  @override
  Future<GoogleIdentity> signIn() async => (idToken: 'id', profile: const Profile('Rina', 'd@x', null));
  @override
  Future<GoogleIdentity?> quietSignIn() async => null;
  @override
  Future<Profile?> quietProfile() async => null;
  @override
  Future<String?> serverAuthCode(List<String> scopes, {bool signedIn = false}) async => null;
  @override
  Future<void> signOut() async {}
  @override
  bool get cancellable => false;
  @override
  void cancel() {}
  @override
  Future<void> prepareSignIn() async {}
  @override
  Stream<GoogleIdentity>? get signInEvents => null;
}

/// A phone whose Google account is still there: no account picker.
class _QuietGoogle extends NoGoogle {
  _QuietGoogle(this.identity);
  final GoogleIdentity? identity;
  @override
  Future<GoogleIdentity?> quietSignIn() async => identity;
}

int _in(Duration d) => DateTime.now().add(d).millisecondsSinceEpoch ~/ 1000;

void main() {
  test('signing in trades the Google ID token for a session, saved with the profile', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions();
    final server = ScriptedServer((m, p, b) => p == '/auth/google' && (b as Map)['id_token'] == 'id'
        ? (200, {'token': 'tok', 'account': 'acc', 'expires_at': 2000000000})
        : (400, {'error': 'no'}));
    final auth = AuthRepository(api: apiOn(server, token: null), sessions: sessions, google: NoGoogle());
    expect(await auth.signInWithGoogle(), 'tok');
    expect((sessions.token, sessions.acc, sessions.exp), ('tok', 'acc', 2000000000));
    expect(await auth.profile(), const Profile('Rina', 'd@x', null));
  });

  test("a browser's own Google button trades its account the same way", () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions();
    final server = ScriptedServer((m, p, b) => p == '/auth/google' && (b as Map)['id_token'] == 'web'
        ? (200, {'token': 'wtok', 'account': 'acc', 'expires_at': 2000000000})
        : (400, {'error': 'no'}));
    final auth = AuthRepository(api: apiOn(server, token: null), sessions: sessions, google: NoGoogle());
    const account = (idToken: 'web', profile: Profile('Rina', 'd@x', null));
    expect(await auth.signInWithGoogleIdentity(account), 'wtok');
    expect((sessions.token, sessions.acc), ('wtok', 'acc'));
    expect(await auth.profile(), account.profile);
  });

  test('a refused sign-in says why and saves nothing', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions();
    final auth = AuthRepository(api: apiOn(ScriptedServer((m, p, b) => (403, {'error': 'akun diblokir'})), token: null), sessions: sessions, google: NoGoogle());
    await expectLater(auth.signInWithGoogle(), throwsA(isA<AuthFailure>().having((e) => e.response.status, 'status', 403)));
    expect(sessions.token, isNull);
  });

  test('a refused session is renewed from the Google account already on the phone', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions('old');
    final server = ScriptedServer((m, p, b) => p == '/auth/google' && (b as Map)['id_token'] == 'id2' ? (200, {'token': 'tok2'}) : (400, {'error': 'no'}));
    final auth = AuthRepository(
      api: apiOn(server, token: 'old'),
      sessions: sessions,
      google: _QuietGoogle((idToken: 'id2', profile: const Profile('Rina', 'd@x', null))),
    );
    expect(await auth.renewSession(), 'tok2');
    expect(sessions.token, 'tok2');
  });

  test('no Google account to renew with (a computer): nothing is sent and the session stays', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions('old');
    final auth = AuthRepository(api: apiOn(ScriptedServer((m, p, b) => (500, {})), token: 'old'), sessions: sessions, google: NoGoogle());
    expect(await auth.renewSession(), isNull);
    expect(sessions.token, 'old');
  });

  AuthRepository saved(MemSessions sessions, GoogleAuth google) => AuthRepository(
    api: apiOn(ScriptedServer((m, p, b) => (200, {'token': 'new', 'account': 'acc', 'expires_at': _in(const Duration(days: 30))})), token: null),
    sessions: sessions,
    google: google,
  );
  const phone = (idToken: 'id', profile: Profile('Rina', 'd@x', null));

  test('a saved session is used until a day before the expiry the server sent', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await saved(MemSessions('tok', 'acc', _in(const Duration(days: 29))), NoGoogle()).savedSession(), 'tok');
  });

  test('a session about to run out is renewed quietly on a phone, and a computer signs in again', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions('tok', 'acc', _in(const Duration(hours: 12)));
    expect(await saved(sessions, _QuietGoogle(phone)).savedSession(), 'new');
    expect(sessions.exp, greaterThan(_in(const Duration(days: 29))));
    expect(await saved(MemSessions('tok', 'acc', _in(const Duration(hours: 12))), NoGoogle()).savedSession(), isNull);
  });

  test('a session saved by an older app (no expiry beside it) is renewed to get one, else kept for the server to judge', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions('opaque');
    expect(await saved(sessions, _QuietGoogle(phone)).savedSession(), 'new');
    expect((sessions.acc, sessions.exp != null), ('acc', true));
    expect(await saved(MemSessions('opaque'), NoGoogle()).savedSession(), 'opaque');
  });

  test('the session is every provider key', () {
    expect(sessionEnv('t').split('\n'), [
      'OPENROUTER_API_KEY=t',
      'GROQ_API_KEY=t',
      'OPENCODE_API_KEY=t',
      'TAVILY_API_KEY=t',
      'OPENROUTER_MODEL=$soraModel',
    ]);
  });

  // A computer has no Google Sign-In plugin (google_sign_in has no Linux/Windows implementation): signing out
  // there must still clear the session instead of throwing halfway.
  testWidgets('sign_out_on_a_computer', (t) async {
    SharedPreferences.setMockInitialValues({'profile': '{"name":"a","email":"b","photo":null}'});
    final deleted = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async {
        if (c.method == 'delete') deleted.add((c.arguments as Map)['key'] as String);
        return null;
      },
    );
    final auth = AuthRepository(api: apiOn(ScriptedServer((m, p, b) => (200, {}))), sessions: SecureSessionStore(), google: NoGoogle());
    await auth.signOut();
    expect(deleted, ['session', 'session_account', 'session_exp']);
    expect((await SharedPreferences.getInstance()).getString('profile'), isNull);
    expect(await auth.profile(), isNull); // and asking who is signed in doesn't throw either
  });

  testWidgets('SecureSessionStore caches session token in memory across concurrent and repeated reads', (t) async {
    var readCalls = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async {
        if (c.method == 'read') {
          readCalls++;
          return 'cached-tok';
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        null,
      ),
    );
    final store = SecureSessionStore();
    final batch = await Future.wait([store.read(), store.read(), store.read()]);
    expect(batch, ['cached-tok', 'cached-tok', 'cached-tok']);
    expect(await store.read(), 'cached-tok');
    expect(readCalls, 1);
    await store.write('next-tok');
    expect(await store.read(), 'next-tok');
    expect(readCalls, 1);
    await store.clear();
    expect(await store.read(), isNull);
    expect(readCalls, 1);
  });
}

