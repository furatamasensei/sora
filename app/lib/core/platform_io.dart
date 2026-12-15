// The phone and the computer (dart:io is here, so the web build never imports this file).
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A browser tab: no files, no plugins that need a native side.
bool get isWeb => false;

bool get isAndroid => Platform.isAndroid;

bool get isIOS => Platform.isIOS;

bool get hasLiveCamera => Platform.isAndroid || Platform.isIOS;

/// A window with a title bar of its own (the desktop chrome); false on the phone and in a browser.
bool get isDesktop => !Platform.isAndroid;

/// What the server's records call this device.
String get platformName => Platform.operatingSystem;

/// Whether Google Sign-In's native picker is here (the phone); a computer and a browser sign in differently.
bool get hasGoogleSignIn => Platform.isAndroid;

/// The app's own folder, for the disk cache.
Future<String> cacheDir() async => '${(await getApplicationSupportDirectory()).path}/http_cache';

/// A small file the desktop build shares with the board's checker tools (`esp32-checker` in the home folder), or
/// null when there is none.
Future<String?> readHomeFile(String name) async {
  try {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null) return null;
    return await File('$home/esp32-checker/$name').readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> writeHomeFile(String name, String text) async {
  try {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null) return;
    await File('$home/esp32-checker/$name').writeAsString(text);
  } catch (_) {}
}

/// [bytes] as a file the share sheet can take; null where there is no share sheet to hand it to (a browser).
Future<String?> saveTemp(String name, List<int> bytes) async {
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes);
    return file.path;
  } catch (_) {
    return null;
  }
}

/// Where a plugin that opens a bundled asset by itself finds [key].
String assetPath(String key) => key;
