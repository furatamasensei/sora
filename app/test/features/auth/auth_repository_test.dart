import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/auth/data/auth_repository.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/auth/data/session_token.dart';

import '../../support/fake_server.dart';

/// A computer: no Google Sign-In plugin.
class NoGoogle implements GoogleAuth {
  @override
  Future<GoogleIdentity> signIn() async => (idToken: 'id', profile: const Profile('Donny', 'd@x', null));
  @override
  Future<GoogleIdentity?> quietSignIn() async => null;
  @override
  Future<Profile?> quietProfile() async => null;
  @override
  Future<String?> serverAuthCode(List<String> scopes) async => null;
  @override
  Future<void> signOut() async {}
  @override
  bool get cancellable => false;
  @override
  void cancel() {}
}

/// A phone whose Google account is still there: no account picker.
class _QuietGoogle extends NoGoogle {
  _QuietGoogle(this.identity);
  final GoogleIdentity? identity;
  @override
  Future<GoogleIdentity?> quietSignIn() async => identity;
}

String _token(DateTime exp) {
  String part(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': '1', 'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

void main() {
  test('signing in trades the Google ID token for a session, saved with the profile', () async {
    SharedPreferences.setMockInitialValues({});
    final sessions = MemSessions();
    final server = ScriptedServer((m, p, b) => p == '/auth/google' && (b as Map)['id_token'] == 'id' ? (200, {'token': 'tok'}) : (400, {'error': 'no'}));
    final auth = AuthRepository(api: apiOn(server, token: null), sessions: sessions, google: NoGoogle());
    expect(await auth.signInWithGoogle(), 'tok');
    expect(sessions.token, 'tok');
    expect(await auth.profile(), const Profile('Donny', 'd@x', null));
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
      google: _QuietGoogle((idToken: 'id2', profile: const Profile('Donny', 'd@x', null))),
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

  final now = DateTime(2026, 11, 19);
  test('a session is fresh until a day before it runs out', () {
    expect(sessionExpired(_token(now.add(const Duration(days: 29))), now: now), isFalse);
    expect(sessionExpired(_token(now.add(const Duration(hours: 12))), now: now), isTrue);
    expect(sessionExpired(_token(now.subtract(const Duration(days: 1))), now: now), isTrue);
  });

  test('a token that cannot be read counts as expired', () {
    expect(sessionExpired('garbage'), isTrue);
    expect(sessionExpired('a.b.c'), isTrue);
  });

  test('the session is every provider key', () {
    expect(sessionEnv('t').split('\n'), ['OPENROUTER_API_KEY=t', 'GROQ_API_KEY=t', 'OPENCODE_API_KEY=t', 'TAVILY_API_KEY=t']);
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
    final auth = AuthRepository(api: apiOn(ScriptedServer((m, p, b) => (200, {}))), sessions: const SecureSessionStore(), google: NoGoogle());
    await auth.signOut();
    expect(deleted, ['session']);
    expect((await SharedPreferences.getInstance()).getString('profile'), isNull);
    expect(await auth.profile(), isNull); // and asking who is signed in doesn't throw either
  });
}

