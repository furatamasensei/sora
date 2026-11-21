import 'dart:convert';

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

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones).
String sessionEnv(String token) => ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY'].map((p) => '${p}_API_KEY=$token').join('\n');
