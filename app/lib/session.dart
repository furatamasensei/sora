// Signing in: Google proves who the user is, the Sorarin server trades that for a session token, and that token
// is the only "key" the app ever holds (in the Android Keystore). The server checks it on every AI call.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final account = await (await _google()).authenticate();
  await _saveProfile(account);
  final idToken = account.authentication.idToken;
  if (idToken == null) throw 'Google tidak memberi token';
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

Future<void> signOut() async {
  await _store.delete(key: 'session');
  await (await SharedPreferences.getInstance()).remove('profile');
  await (await _google()).signOut(); // next sign-in shows the account picker again
}

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones).
String sessionEnv(String token) =>
    ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY'].map((p) => '${p}_API_KEY=$token').join('\n');
