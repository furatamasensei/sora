import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the Sorarin session token lives (the only "key" the app holds: the Android Keystore, the desktop keyring).
/// The token is opaque, so what the app needs from it comes beside it from the server: the Play account id and the
/// expiry (Unix seconds); both are null for a session saved by an older app.
abstract interface class SessionStore {
  Future<String?> read();
  Future<String?> account();
  Future<int?> expiresAt();
  Future<void> write(String token, {String? account, int? expiresAt});
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  const SecureSessionStore([this._store = const FlutterSecureStorage()]);
  final FlutterSecureStorage _store;
  static const _key = 'session', _account = 'session_account', _exp = 'session_exp';

  @override
  Future<String?> read() => _store.read(key: _key);
  @override
  Future<String?> account() => _store.read(key: _account);
  @override
  Future<int?> expiresAt() async => int.tryParse(await _store.read(key: _exp) ?? '');
  @override
  Future<void> write(String token, {String? account, int? expiresAt}) async {
    await _store.write(key: _key, value: token);
    await _store.write(key: _account, value: account);
    await _store.write(key: _exp, value: expiresAt?.toString());
  }

  @override
  Future<void> clear() async {
    for (final k in [_key, _account, _exp]) {
      await _store.delete(key: k);
    }
  }
}
