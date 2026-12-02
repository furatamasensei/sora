// Google proves who the user is. The phone uses Google Sign-In; a computer opens the browser and catches the reply
// on a one-shot loopback server (PKCE). Also asks Google for the server's Calendar grant.
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config.dart';
import '../../assistant/engine/engine_texts.dart';
import 'profile.dart';

/// A Google ID token and who it belongs to.
typedef GoogleIdentity = ({String idToken, Profile profile});

abstract interface class GoogleAuth {
  /// Google's account picker (phone) or the browser (computer).
  Future<GoogleIdentity> signIn();

  /// The account Google already knows, without any UI; null when there is none (or on a computer).
  Future<Profile?> quietProfile();

  /// That same account's ID token, without any UI: a session the server refuses is renewed from it. Null when
  /// there is no account to reuse (a computer) or Google gives no token.
  Future<GoogleIdentity?> quietSignIn();

  /// A server auth code for `scopes` (the server trades it for a refresh token); null when declined.
  Future<String?> serverAuthCode(List<String> scopes);

  Future<void> signOut();

  /// The sign-in waits for the browser (a computer): it can be called off.
  bool get cancellable;
  void cancel();
}

class PlatformGoogleAuth implements GoogleAuth {
  PlatformGoogleAuth({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 20)));
  final Dio _dio;
  bool _ready = false;
  HttpServer? _loopback;

  Future<GoogleSignIn> _google() async {
    if (!_ready) {
      await GoogleSignIn.instance.initialize(serverClientId: webClientId);
      _ready = true;
    }
    return GoogleSignIn.instance;
  }

  Profile _profileOf(GoogleSignInAccount a) => Profile(a.displayName ?? a.email, a.email, a.photoUrl);

  @override
  Future<GoogleIdentity> signIn() async {
    if (!Platform.isAndroid) return _desktop();
    final a = await (await _google()).authenticate();
    return (idToken: a.authentication.idToken ?? (throw 'Google tidak memberi token'), profile: _profileOf(a)); // l10n-ignore: internal exception, the page shows authSignInFailed
  }

  @override
  Future<Profile?> quietProfile() async {
    if (!Platform.isAndroid) return null; // no Google Sign-In plugin on a computer: the browser sign-in saved it
    try {
      final a = await (await _google()).attemptLightweightAuthentication();
      return a == null ? null : _profileOf(a);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<GoogleIdentity?> quietSignIn() async {
    if (!Platform.isAndroid) return null; // no Google Sign-In plugin on a computer: the browser sign-in asks
    try {
      final a = await (await _google()).attemptLightweightAuthentication();
      final idToken = a?.authentication.idToken;
      return a == null || idToken == null ? null : (idToken: idToken, profile: _profileOf(a));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> serverAuthCode(List<String> scopes) async {
    try {
      return (await (await _google()).authorizationClient.authorizeServer(scopes))?.serverAuthCode;
    } on GoogleSignInException catch (e) {
      // The owner closed Google's screen: nothing to show. Anything else is a real failure.
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) return null;
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    // next sign-in shows the account picker again (the computer's browser sign-in asks every time anyway)
    if (Platform.isAndroid) await (await _google()).signOut();
  }

  @override
  bool get cancellable => _loopback != null;

  @override
  void cancel() => _loopback?.close(force: true);

  /// The browser, back to a one-shot server on 127.0.0.1 (loopback + PKCE), the code traded for an ID token.
  Future<GoogleIdentity> _desktop() async {
    if (desktopClientId.isEmpty) throw 'login desktop belum disiapkan (OAuth client Desktop belum ada)'; // l10n-ignore: internal exception, the page shows authSignInFailed
    final rnd = Random.secure();
    String random(int n) => base64Url.encode(List.generate(n, (_) => rnd.nextInt(256))).replaceAll('=', '');
    final (verifier, state) = (random(48), random(16));
    final challenge = base64Url.encode(sha256.convert(utf8.encode(verifier)).bytes).replaceAll('=', '');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _loopback = server;
    final redirect = 'http://127.0.0.1:${server.port}';
    try {
      final auth = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': desktopClientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': 'openid email profile',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': state,
        'prompt': 'select_account',
      });
      if (!await launchUrl(auth)) throw 'browser tidak terbuka'; // l10n-ignore: internal exception, the page shows authSignInFailed
      final HttpRequest req;
      try {
        req = await server.first.timeout(const Duration(minutes: 5), onTimeout: () => throw 'login tidak selesai dalam 5 menit'); // l10n-ignore: internal exception, the page shows authSignInFailed
      } on StateError {
        throw 'login dibatalkan'; // cancel() closed the server: no request will come
      }
      final q = req.uri.queryParameters;
      req.response
        ..headers.contentType = ContentType.html
        ..write('<p style="font-family:sans-serif">${engineTexts.authDesktopDone}</p>');
      await req.response.close();
      if (q['state'] != state) throw 'login ditolak (state tidak cocok)'; // l10n-ignore: internal exception, the page shows authSignInFailed
      final code = q['code'] ?? (throw 'login dibatalkan: ${q['error'] ?? 'tanpa kode'}');
      final r = await _dio.post<Map<String, dynamic>>(
        'https://oauth2.googleapis.com/token',
        data: {
          'code': code,
          'client_id': desktopClientId,
          'client_secret': desktopClientSecret,
          'redirect_uri': redirect,
          'grant_type': 'authorization_code',
          'code_verifier': verifier,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType, validateStatus: (_) => true),
      );
      final body = r.data ?? const {};
      final idToken = body['id_token'] as String? ?? (throw 'Google menolak: ${body['error'] ?? r.statusCode}');
      final c = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(idToken.split('.')[1])))) as Map;
      return (idToken: idToken, profile: Profile('${c['name'] ?? c['email']}', '${c['email']}', c['picture'] as String?));
    } finally {
      _loopback = null;
      await server.close(force: true);
    }
  }
}
