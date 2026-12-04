import 'dart:io';

String _path(String name) {
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
  return '$home/esp32-checker/$name';
}

String? readPref(String name) {
  try {
    return File(_path(name)).readAsStringSync().trim();
  } catch (_) {
    return null; // no file yet (or unreadable): the device's own
  }
}

void writePref(String name, String value) {
  try {
    final f = File(_path(name));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(value);
  } catch (_) {}
}