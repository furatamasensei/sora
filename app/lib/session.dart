// Signing in: Google proves who the user is, the Sorarin server trades that for a session token, and that token
// is the only "key" the app ever holds (in the Android Keystore). The server checks it on every AI call.
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const sorarinServer = 'https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io';

/// The Web OAuth client: Google puts it in the ID token's audience, which is what the server checks.
const _webClientId = '626188885958-v3t42ko9ges2j47lrph0b0kvb3dsjr6l.apps.googleusercontent.com';

const _store = FlutterSecureStorage();
bool _googleReady = false;

/// The saved session token, or null when there is none or it has (nearly) run out.
Future<String?> savedSession() async {
  final t = await _store.read(key: 'session');
  return t != null && !sessionExpired(t) ? t : null;
}

/// True when a session token can't be read or expires within a day (signing in again then beats a refusal
/// halfway through a request).
bool sessionExpired(String token, {DateTime? now}) {
  try {
    final payload = token.split('.')[1];
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload)))) as Map;
    final exp = DateTime.fromMillisecondsSinceEpoch((claims['exp'] as int) * 1000);
    return !(now ?? DateTime.now()).add(const Duration(days: 1)).isBefore(exp);
  } catch (_) {
    return true;
  }
}

/// Who is signed in, for the avatar and the profile page (not a secret: kept in plain preferences).
class Profile {
  const Profile(this.name, this.email, this.photo);
  final String name, email;
  final String? photo;

  static Profile? fromJson(String? s) {
    if (s == null) return null;
    final m = jsonDecode(s) as Map;
    return Profile(m['name'] as String, m['email'] as String, m['photo'] as String?);
  }

  String toJson() => jsonEncode({'name': name, 'email': email, 'photo': photo});
}

Future<GoogleSignIn> _google() async {
  if (!_googleReady) {
    await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
    _googleReady = true;
  }
  return GoogleSignIn.instance;
}

Future<void> _saveProfile(GoogleSignInAccount a) async => (await SharedPreferences.getInstance())
    .setString('profile', Profile(a.displayName ?? a.email, a.email, a.photoUrl).toJson());

/// The signed-in account; asks Google quietly (no UI) when it isn't known yet, e.g. signed in by an older build.
Future<Profile?> profile() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = Profile.fromJson(prefs.getString('profile'));
  if (saved != null) return saved;
  if (!Platform.isAndroid) return null; // no Google Sign-In plugin on a computer: the browser sign-in saved it
  try {
    final a = await (await _google()).attemptLightweightAuthentication();
    if (a == null) return null;
    await _saveProfile(a);
    return Profile.fromJson(prefs.getString('profile'));
  } catch (_) {
    return null;
  }
}

/// Google's account picker, then the server's session token (saved). Throws with a message to show.
Future<String> signInWithGoogle() async {
  final String idToken;
  if (Platform.isAndroid) {
    final account = await (await _google()).authenticate();
    await _saveProfile(account);
    idToken = account.authentication.idToken ?? (throw 'Google tidak memberi token');
  } else {
    idToken = await _desktopIdToken();
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.postUrl(Uri.parse('$sorarinServer/auth/google'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'id_token': idToken}));
    final res = await req.close();
    final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    if (res.statusCode != 200) throw body['error'] ?? 'server menolak (${res.statusCode})';
    final token = body['token'] as String;
    await _store.write(key: 'session', value: token);
    return token;
  } finally {
    client.close();
  }
}

/// A JSON call to the Sorarin server as the signed-in user: (HTTP status, decoded body or its raw text).
/// No session at all counts as 401, like an expired one.
Future<(int, dynamic)> api(String method, String path, {Object? body}) async {
  final token = await savedSession();
  if (token == null) return (401, null);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.openUrl(method, Uri.parse('$sorarinServer$path'));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    dynamic data = text;
    try {
      data = jsonDecode(text);
    } catch (_) {} // not JSON (e.g. a proxy's error page): keep the text
    return (res.statusCode, data);
  } finally {
    client.close();
  }
}

/// Google Calendar for every device: the user lets the Sorarin server use their calendar once (it keeps the
/// grant sealed); the phone, computers and glasses then reach it through the server.
const _calendarScope = 'https://www.googleapis.com/auth/calendar.events';

Future<bool> calendarConnected() async {
  final (status, data) = await api('GET', '/calendar/status');
  return status == 200 && data is Map && data['connected'] == true;
}

Future<bool> connectCalendar() async {
  final grant = await (await _google()).authorizationClient.authorizeServer(const [_calendarScope]);
  if (grant == null) return false;
  final (status, _) = await api('POST', '/calendar/connect', body: {'code': grant.serverAuthCode});
  return status == 200;
}

Future<void> signOut() async {
  await _store.delete(key: 'session');
  await (await SharedPreferences.getInstance()).remove('profile');
  // next sign-in shows the account picker again (the computer's browser sign-in asks every time anyway)
  if (Platform.isAndroid) await (await _google()).signOut();
}

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones).
String sessionEnv(String token) =>
    ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY'].map((p) => '${p}_API_KEY=$token').join('\n');

/// The "Desktop app" OAuth client (same Google Cloud project as the Web one; its id must be in the server's
/// GOOGLE_CLIENT_IDS), from app/.env via `--dart-define-from-file=.env`. Google treats an installed app's secret as not
/// confidential.
const _desktopClientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
const _desktopClientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

HttpServer? _loopback;

/// The sign-in waits for the browser (a computer): it can be called off.
bool get signInCancellable => _loopback != null;

/// Calls off a sign-in waiting for the browser; it then fails with "login dibatalkan".
void cancelSignIn() => _loopback?.close(force: true);

/// Google sign-in on a computer: the browser, back to a one-shot server on 127.0.0.1 (loopback + PKCE), the code
/// traded for an ID token. Saves the profile like the phone's sign-in.
Future<String> _desktopIdToken() async {
  if (_desktopClientId.isEmpty) throw 'login desktop belum disiapkan (OAuth client Desktop belum ada)';
  final rnd = Random.secure();
  String random(int n) => base64Url.encode(List.generate(n, (_) => rnd.nextInt(256))).replaceAll('=', '');
  final (verifier, state) = (random(48), random(16));
  final challenge = base64Url.encode(sha256.convert(utf8.encode(verifier)).bytes).replaceAll('=', '');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  _loopback = server;
  final redirect = 'http://127.0.0.1:${server.port}';
  try {
    final auth = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': _desktopClientId,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': 'openid email profile',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'prompt': 'select_account',
    });
    if (!await launchUrl(auth)) throw 'browser tidak terbuka';
    final HttpRequest req;
    try {
      req = await server.first.timeout(const Duration(minutes: 5), onTimeout: () => throw 'login tidak selesai dalam 5 menit');
    } on StateError {
      throw 'login dibatalkan'; // cancelSignIn closed the server: no request will come
    }
    final q = req.uri.queryParameters;
    req.response
      ..headers.contentType = ContentType.html
      ..write('<p style="font-family:sans-serif">Login selesai, kembali ke aplikasi.</p>');
    await req.response.close();
    if (q['state'] != state) throw 'login ditolak (state tidak cocok)';
    final code = q['code'] ?? (throw 'login dibatalkan: ${q['error'] ?? 'tanpa kode'}');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final r = await client.postUrl(Uri.parse('https://oauth2.googleapis.com/token'));
      r.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
      r.write(Uri(queryParameters: {
        'code': code,
        'client_id': _desktopClientId,
        'client_secret': _desktopClientSecret,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      }).query);
      final res = await r.close();
      final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      final idToken = body['id_token'] as String? ?? (throw 'Google menolak: ${body['error'] ?? res.statusCode}');
      final c = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(idToken.split('.')[1])))) as Map;
      await (await SharedPreferences.getInstance()).setString(
        'profile',
        Profile('${c['name'] ?? c['email']}', '${c['email']}', c['picture'] as String?).toJson(),
      );
      return idToken;
    } finally {
      client.close();
    }
  } finally {
    _loopback = null;
    await server.close(force: true);
  }
}

// Signing a computer in with the phone (like WhatsApp Web): the computer shows a one-time code as a QR, the
// signed-in phone approves it, the computer's poll then gets its own session for the same account.

const loginQrPrefix = 'sorarin-login:';
final _loginCode = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// The code in a scanned Sorarin login QR, or null for any other QR.
String? loginCodeFrom(String scanned) {
  if (!scanned.startsWith(loginQrPrefix)) return null;
  final code = scanned.substring(loginQrPrefix.length);
  return _loginCode.hasMatch(code) ? code : null;
}

/// The computer's code has run out: make a new one.
class LoginCodeExpired implements Exception {}

/// A call to the server without a session: (HTTP status, decoded body or null).
Future<(int, Map?)> _publicCall(String method, String path, {Map<String, String> headers = const {}}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.openUrl(method, Uri.parse('$sorarinServer$path'));
    headers.forEach(req.headers.set);
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map? body;
    try {
      body = jsonDecode(text) as Map;
    } catch (_) {} // not JSON (e.g. a proxy's error page)
    return (res.statusCode, body);
  } finally {
    client.close();
  }
}

/// A fresh one-time code for the computer's QR, and the secret only this computer polls with (never in the QR).
Future<(String, String)> newLoginCode() async {
  final (status, body) = await _publicCall('POST', '/auth/qr');
  if (status != 200 || body == null) throw body?['error'] ?? 'server menolak ($status)';
  return (body['code'] as String, body['secret'] as String);
}

/// The session once the phone has approved [code] (saved, with the profile, like a Google sign-in); null while
/// it waits. Throws [LoginCodeExpired] when the code has run out.
Future<String?> pollLoginCode(String code, String secret) async {
  final (status, body) = await _publicCall('GET', '/auth/qr/$code', headers: {'x-qr-secret': secret});
  if (status == 202) return null;
  if (status == 410) throw LoginCodeExpired();
  if (status != 200 || body == null) throw body?['error'] ?? 'server menolak ($status)';
  final token = body['token'] as String;
  final (name, email) = ('${body['name'] ?? ''}', '${body['email']}');
  await (await SharedPreferences.getInstance())
      .setString('profile', Profile(name.isEmpty ? email : name, email, body['photo'] as String?).toJson());
  await _store.write(key: 'session', value: token);
  return token;
}

/// The phone approves a computer's code: that computer signs in to this account.
Future<void> approveLoginCode(String code) async {
  final p = await profile();
  final (status, body) =
      await api('POST', '/auth/qr/approve', body: {'code': code, 'name': p?.name ?? '', 'photo': p?.photo});
  if (status == 401) throw 'sesi HP habis, masuk lagi dulu';
  if (status != 204) throw (body is Map ? body['error'] : null) ?? 'server menolak ($status)';
}
