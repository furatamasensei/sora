// Signing in: Google proves who the user is, the Sorarin server trades that for a session token, and that token
// is the only "key" the app ever holds (in the Android Keystore). The server checks it on every AI call.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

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

/// Google's account picker, then the server's session token (saved). Throws with a message to show.
Future<String> signInWithGoogle() async {
  final google = GoogleSignIn.instance;
  if (!_googleReady) {
    await google.initialize(serverClientId: _webClientId);
    _googleReady = true;
  }
  final idToken = (await google.authenticate()).authentication.idToken;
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

Future<void> signOut() async {
  await _store.delete(key: 'session');
  if (_googleReady) await GoogleSignIn.instance.signOut();
}

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones).
String sessionEnv(String token) =>
    ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY'].map((p) => '${p}_API_KEY=$token').join('\n');
