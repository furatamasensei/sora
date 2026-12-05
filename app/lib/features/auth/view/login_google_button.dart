// The way into Google differs by platform: the app's own button (the phone's picker, a computer's browser tab) or
// Google's SDK-rendered button, the only one a browser accepts.
export 'login_google_button_io.dart' if (dart.library.js_interop) 'login_google_button_web.dart' show LoginGoogleButton;
