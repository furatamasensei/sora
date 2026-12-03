// A small setting kept per device — the language, the theme — read before the first frame builds: a file on the phone
// and the computer (~/esp32-checker), the page's own storage in a browser.
export 'prefs_io.dart' if (dart.library.js_interop) 'prefs_web.dart';