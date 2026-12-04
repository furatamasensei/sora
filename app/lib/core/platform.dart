// What differs between the phone, the computer and the browser, behind one import. A file that needs dart:io or a
// platform plugin is picked here, so the web build never reaches it.
export 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart';