// Google proves who the user is. The interface is shared; the implementation follows the platform (the phone's
// picker, the computer's loopback browser flow, the browser's own Identity Services).
import 'profile.dart';

export 'google_auth_platform.dart';
/// A Google ID token and who it belongs to.
typedef GoogleIdentity = ({String idToken, Profile profile});

abstract interface class GoogleAuth {
  /// Google on the phone (the account it already has, else its chooser) or the browser (computer).
  Future<GoogleIdentity> signIn();

  /// The account Google already knows, without any UI; null when there is none (or on a computer).
  Future<Profile?> quietProfile();

  /// That same account's ID token, without any UI: a session the server refuses is renewed from it. Null when
  /// there is no account to reuse (a computer) or Google gives no token.
  Future<GoogleIdentity?> quietSignIn();

  /// A server auth code for `scopes` (the server trades it for a refresh token); null when declined. With
  /// [signedIn] the account that just signed in is asked, instead of letting the owner pick one.
  Future<String?> serverAuthCode(List<String> scopes, {bool signedIn = false});

  Future<void> signOut();

  /// The sign-in waits for the browser (a computer): it can be called off.
  bool get cancellable;
  void cancel();

  /// Prepares the platform's own sign-in UI: a browser loads Google's SDK, which renders the only button that may
  /// start a sign-in there. A no-op on the phone and a computer.
  Future<void> prepareSignIn();

  /// The accounts a platform-owned sign-in button reports (a browser), or null where the app's own button starts the
  /// flow (the phone's picker, a computer's browser tab).
  Stream<GoogleIdentity>? get signInEvents;
}
