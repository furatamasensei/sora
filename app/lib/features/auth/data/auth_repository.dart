// Signing in: Google proves who the user is, the Sorarin server trades that for a session token, and that token is
// the only "key" the app holds. Also signing a computer in with the phone (like WhatsApp Web): the computer shows a
// one-time code as a QR, the signed-in phone approves it, the computer's poll then gets its own session.
import '../../../core/network/api_client.dart';
import '../../../core/storage/session_store.dart';
import 'google_auth.dart';
import 'profile.dart';

const loginQrPrefix = 'sorarin-login:';
final _loginCode = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// The code in a scanned Sorarin login QR, or null for any other QR.
String? loginCodeFrom(String scanned) {
  if (!scanned.startsWith(loginQrPrefix)) return null;
  final code = scanned.substring(loginQrPrefix.length);
  return _loginCode.hasMatch(code) ? code : null;
}

/// The server refused; the page shows [userError] of its response in the app's language.
class AuthFailure implements Exception {
  const AuthFailure(this.response);
  final ApiResponse response;
  @override
  String toString() => 'server refused (${response.status})';
}

/// The computer's code has run out: make a new one.
class LoginCodeExpired implements Exception {}

class AuthRepository {
  AuthRepository({required this._api, required this._sessions, required this._google, this._profiles = const ProfileStore()});

  final ApiClient _api;
  final SessionStore _sessions;
  final GoogleAuth _google;
  final ProfileStore _profiles;

  /// The saved session token, renewed quietly when it (nearly) ran out; null when there is none to use.
  Future<String?> savedSession() async {
    final t = await _sessions.read();
    if (t == null) return null;
    final exp = await _sessions.expiresAt();
    // saved by an older app (no expiry beside it): renewing also brings it; offline, the server decides later
    if (exp == null) return await renewSession() ?? t;
    final fresh = DateTime.now().add(const Duration(days: 1)).isBefore(DateTime.fromMillisecondsSinceEpoch(exp * 1000));
    return fresh ? t : renewSession();
  }

  /// Saves the session from the server's reply: the opaque token with the account id and expiry beside it.
  Future<String> _save(Map<dynamic, dynamic> reply) async {
    final token = reply['token'] as String;
    await _sessions.write(token, account: reply['account'] as String?, expiresAt: (reply['expires_at'] as num?)?.toInt());
    return token;
  }

  /// Google's account picker, then the server's session token (saved). Throws [AuthFailure] when the server refuses.
  Future<String> signInWithGoogle() async => signInWithGoogleIdentity(await _google.signIn());

  /// The account Google's own button signed in (a browser), traded for the server's session token (saved).
  Future<String> signInWithGoogleIdentity(GoogleIdentity id) async {
    await _profiles.write(id.profile);
    final r = await _api.public('POST', '/auth/google', body: {'id_token': id.idToken});
    if (!r.ok) throw AuthFailure(r);
    return _save(r.data as Map);
  }

  /// Prepares Google's own sign-in UI where the platform has one (a browser).
  Future<void> prepareSignIn() => _google.prepareSignIn();

  /// The accounts a platform-owned sign-in button reports (a browser); null elsewhere.
  Stream<GoogleIdentity>? get signInEvents => _google.signInEvents;

  /// The session the server refused is traded for a new one from the Google account already on the phone, with no
  /// UI; null when there is none to reuse (a computer) or Google refuses, and the app signs in by hand.
  Future<String?> renewSession() async {
    final id = await _google.quietSignIn();
    if (id == null) return null;
    final r = await _api.public('POST', '/auth/google', body: {'id_token': id.idToken});
    if (!r.ok || r.data is! Map || (r.data as Map)['token'] is! String) return null;
    await _profiles.write(id.profile);
    return _save(r.data as Map);
  }

  bool get signInCancellable => _google.cancellable;
  void cancelSignIn() => _google.cancel();

  /// The signed-in account; asks Google quietly (no UI) when it isn't known yet.
  Future<Profile?> profile() async {
    final saved = await _profiles.read();
    if (saved != null) return saved;
    final p = await _google.quietProfile();
    if (p != null) await _profiles.write(p);
    return p;
  }

  /// Deletes the account on the server for good (`DELETE /account`); a 409 `account_subscription_active` means a
  /// subscription still renews and must be cancelled first.
  Future<ApiResponse> deleteAccount() => _api.send('DELETE', '/account');

  Future<void> signOut() async {
    await _sessions.clear();
    await _profiles.clear();
    await _api.clearCache();
    await _google.signOut();
  }

  /// A fresh one-time code for the computer's QR, and the secret only this computer polls with (never in the QR).
  Future<(String, String)> newLoginCode() async {
    final r = await _api.public('POST', '/auth/qr');
    if (!r.ok || r.data is! Map) throw AuthFailure(r);
    final b = r.data as Map;
    return (b['code'] as String, b['secret'] as String);
  }

  /// The session once the phone has approved `code` (saved, with the profile); null while it waits. Throws
  /// [LoginCodeExpired] when the code has run out.
  Future<String?> pollLoginCode(String code, String secret) async {
    final r = await _api.public('GET', '/auth/qr/$code', headers: {'x-qr-secret': secret});
    if (r.status == 202) return null;
    if (r.status == 410) throw LoginCodeExpired();
    if (!r.ok || r.data is! Map) throw AuthFailure(r);
    final b = r.data as Map;
    final (name, email) = ('${b['name'] ?? ''}', '${b['email']}');
    await _profiles.write(Profile(name.isEmpty ? email : name, email, b['photo'] as String?));
    return _save(b);
  }

  /// The phone approves a computer's code: that computer signs in to this account.
  Future<void> approveLoginCode(String code) async {
    final p = await profile();
    final r = await _api.send('POST', '/auth/qr/approve', body: {'code': code, 'name': p?.name ?? '', 'photo': p?.photo});
        if (r.status != 204) throw AuthFailure(r);
  }
}
