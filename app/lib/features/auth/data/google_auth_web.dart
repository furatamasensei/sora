// A browser tab signs in with Google Identity Services in the page itself (google_sign_in_web): no picker plugin, no
// loopback server.
import 'package:google_sign_in/google_sign_in.dart' hide GoogleIdentity;

import '../../../core/config.dart';
import 'google_auth.dart';
import 'profile.dart';

class PlatformGoogleAuth implements GoogleAuth {
  bool _ready = false;

  Future<GoogleSignIn> _google() async {
    if (!_ready) {
      await GoogleSignIn.instance.initialize(clientId: webClientId, serverClientId: webClientId);
      _ready = true;
    }
    return GoogleSignIn.instance;
  }

  Profile _profileOf(GoogleSignInAccount a) => Profile(a.displayName ?? a.email, a.email, a.photoUrl);

  /// The browser's account chooser (a popup, so no page can call it back).
  @override
  Future<GoogleIdentity> signIn() async {
    final a = await (await _google()).authenticate();
    return (
      idToken: a.authentication.idToken ?? (throw 'Google tidak memberi token'), // l10n-ignore: internal exception, the page shows authSignInFailed
      profile: _profileOf(a),
    );
  }

  /// The account the page already knows, without any UI.
  @override
  Future<Profile?> quietProfile() async {
    try {
      final a = await (await _google()).attemptLightweightAuthentication();
      return a == null ? null : _profileOf(a);
    } catch (_) {
      return null;
    }
  }

  /// That same account's ID token, for renewing a session the server refused.
  @override
  Future<GoogleIdentity?> quietSignIn() async {
    try {
      final a = await (await _google()).attemptLightweightAuthentication();
      final idToken = a?.authentication.idToken;
      return a == null || idToken == null ? null : (idToken: idToken, profile: _profileOf(a));
    } catch (_) {
      return null;
    }
  }

  /// A server auth code for `scopes` (the server trades it for a refresh token); null when declined.
  @override
  Future<String?> serverAuthCode(List<String> scopes) async {
    try {
      return (await (await _google()).authorizationClient.authorizeServer(scopes))?.serverAuthCode;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) return null;
      rethrow;
    }
  }

  @override
  Future<void> signOut() => GoogleSignIn.instance.signOut();

  /// A popup closes by itself: nothing to call off here.
  @override
  bool get cancellable => false;

  @override
  void cancel() {}
}