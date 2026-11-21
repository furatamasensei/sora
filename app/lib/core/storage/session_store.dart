import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the Sorarin session token lives (the only "key" the app holds: the Android Keystore, the desktop keyring).
abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  const SecureSessionStore([this._store = const FlutterSecureStorage()]);
  final FlutterSecureStorage _store;
  static const _key = 'session';

  @override
  Future<String?> read() => _store.read(key: _key);
  @override
  Future<void> write(String token) => _store.write(key: _key, value: token);
  @override
  Future<void> clear() => _store.delete(key: _key);
}
