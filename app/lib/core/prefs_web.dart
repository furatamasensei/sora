import 'dart:js_interop';

@JS('localStorage.getItem')
external String? _get(String key);

@JS('localStorage.setItem')
external void _set(String key, String value);

/// `pref.locale`, `pref.theme`: a page's storage, so it survives a reload the way the phone's file does.
String? readPref(String name) {
  try {
    final value = _get('pref.$name')?.trim();
    return value == null || value.isEmpty ? null : value;
  } catch (_) {
    return null; // private mode, storage disabled: the device's own
  }
}

void writePref(String name, String value) {
  try {
    _set('pref.$name', value);
  } catch (_) {}
}