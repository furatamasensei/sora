// A browser tab signs in with Google Identity Services in the page itself (google_sign_in_web): no picker plugin, no
// loopback server. Google's web SDK has no call that returns an account to an app-owned button, so the page's own
// button opens the browser's account card (One Tap) and the account comes back on the SDK's event stream.
import 'dart:async';

import 'package:google_sign_in/google_sign_in.dart' hide GoogleIdentity;

import '../../../core/config.dart';
import 'google_auth.dart';
import 'profile.dart';

class PlatformGoogleAuth implements GoogleAuth {
  PlatformGoogleAuth() {
    // the SDK loads before the first click, so opening its card keeps the click's user activation
    unawaited(_google());
  }

  Future<GoogleSignIn>? _googleFuture;

  /// One initialization for every caller: Google's SDK refuses a second one.
  Future<GoogleSignIn> _google() => _googleFuture ??= _initialize();

  Future<GoogleSignIn> _initialize() async {
    final google = GoogleSignIn.instance;
    // a browser's token audience is the page's own web client; serverClientId belongs to a native picker
    await google.initialize(clientId: webClientId);
    return google;
  }

  Profile _profileOf(GoogleSignInAccount a) => Profile(a.displayName ?? a.email, a.email, a.photoUrl);

  GoogleIdentity _identityOf(GoogleSignInAccount a) => (
    idToken: a.authentication.idToken ?? (throw 'Google tidak memberi token'), // l10n-ignore: internal exception, the page shows authSignInFailed
    profile: _profileOf(a),
  );

  /// The account the browser's own card (One Tap) signed in; the SDK reports it on its event stream rather than
  /// returning it from the call that opens the card.
  @override
  Future<GoogleIdentity> signIn() async {
    final google = await _google();
    final account = Completer<GoogleSignInAccount>();
    final events = google.authenticationEvents.listen(
      (e) {
        if (e is GoogleSignInAuthenticationEventSignIn && !account.isCompleted) account.complete(e.user);
      },
      onError: (Object e, StackTrace s) {
        if (!account.isCompleted) account.completeError(e, s);
      },
    );
    try {
      google.attemptLightweightAuthentication(); // opens the card; its answer arrives on the stream above
      // a card that never shows (no Google session, an origin Google refuses) must not leave the page waiting
      return _identityOf(
        await account.future.timeout(
          const Duration(minutes: 2),
          onTimeout: () => throw 'Google tidak menjawab', // l10n-ignore: internal exception, the page shows authSignInFailed
        ),
      );
    } finally {
      await events.cancel();
    }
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
  Future<void> signOut() async => (await _google()).signOut();

  /// The account card closes by itself: nothing to call off here.
  @override
  bool get cancellable => false;

  @override
  void cancel() {}
}
