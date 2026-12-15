// A browser tab signs in with Google Identity Services in the page itself (google_sign_in_web): no picker plugin, no
// loopback server. Google's SDK only allows the button it renders to start a sign-in, so the page shows that button
// (login_google_button_web.dart) and this file reports the account it signs in.
import 'dart:async';

import 'package:google_sign_in/google_sign_in.dart' hide GoogleIdentity;

import '../../../core/config.dart';
import 'google_auth.dart';
import 'profile.dart';

class PlatformGoogleAuth implements GoogleAuth {
  Future<GoogleSignIn>? _googleFuture;
  Stream<GoogleIdentity>? _signInEvents;

  /// One initialization for every caller: Google's SDK refuses a second one.
  Future<GoogleSignIn> _google() => _googleFuture ??= _initialize();

  Future<GoogleSignIn> _initialize() async {
    final google = GoogleSignIn.instance;
    // A browser's token audience is the page's own web client; serverClientId belongs to a native picker.
    await google.initialize(clientId: webClientId);
    return google;
  }

  Profile _profileOf(GoogleSignInAccount a) => Profile(a.displayName ?? a.email, a.email, a.photoUrl);

  GoogleIdentity _identityOf(GoogleSignInAccount a) => (
    idToken: a.authentication.idToken ?? (throw 'Google tidak memberi token'), // l10n-ignore: internal exception, the page shows authSignInFailed
    profile: _profileOf(a),
  );

  @override
  Future<void> prepareSignIn() async {
    final google = await _google();
    _signInEvents ??= google.authenticationEvents
        .where((e) => e is GoogleSignInAuthenticationEventSignIn)
        .map((e) => _identityOf((e as GoogleSignInAuthenticationEventSignIn).user));
  }

  @override
  Stream<GoogleIdentity>? get signInEvents => _signInEvents;

  /// The page shows Google's own button; nothing calls this on the web.
  @override
  Future<GoogleIdentity> signIn() => throw UnsupportedError("a browser signs in with Google's own button");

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
  Future<String?> serverAuthCode(List<String> scopes, {bool signedIn = false}) async {
    try {
      return (await (await _google()).authorizationClient.authorizeServer(scopes))?.serverAuthCode;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) return null;
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    // only when the SDK was used: a QR sign-in never loaded it
    if (_googleFuture != null) await (await _google()).signOut();
  }

  /// Google's button closes by itself: nothing to call off here.
  @override
  bool get cancellable => false;

  @override
  void cancel() {}
}
