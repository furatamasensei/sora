// A browser tab. No dart:io here: the phone's and the computer's file work has nothing to do in a page.
bool get isWeb => true;

bool get isAndroid => false;

bool get isIOS => false;

bool get hasLiveCamera => false;

/// False in a browser: there is no window frame to replace (see `app.dart`).
bool get isDesktop => false;

/// What the server's records call this device.
String get platformName => 'web';

/// Google Identity Services runs in the page itself, not through the native picker.
bool get hasGoogleSignIn => true;

/// The browser keeps the disk cache in memory (see `services_web.dart`), so there is no folder.
Future<String> cacheDir() async => '';

Future<String?> readHomeFile(String name) async => null;

Future<void> writeHomeFile(String name, String text) async {}

/// No share sheet in a page: the caller downloads instead, or does nothing.
Future<String?> saveTemp(String name, List<int> bytes) async => null;

/// Where a plugin that opens a bundled asset by itself finds [key]: Flutter serves every asset under `assets/`.
String assetPath(String key) => 'assets/$key';
