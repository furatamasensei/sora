// The desktop window frame on a computer; a browser tab has none (desktop_chrome_web.dart passes the UI through).
export 'desktop_chrome.dart' if (dart.library.js_interop) 'desktop_chrome_web.dart';
