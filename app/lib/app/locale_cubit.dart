import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../core/prefs.dart';

/// The app's languages, each named in itself (shown as is in every language). `pt` is Brazilian Portuguese.
const appLanguages = {
  'en': 'English (US)',
  'ja': '日本語',
  'pt': 'Português (Brasil)',
  'id': 'Bahasa Indonesia',
};

/// The language the user picked, or null for the device's (Flutter then falls back to English when unsupported).
/// Kept per device next to the theme: a file on the phone and the computer, the page's storage in a browser.
class LocaleCubit extends Cubit<Locale?> {
  LocaleCubit({String? Function()? read, void Function(String)? write})
    : _read = read ?? (() => readPref('locale')),
      _write = write ?? ((code) => writePref('locale', code)),
      super(null) {
    final code = _read()?.trim() ?? '';
    if (appLanguages.containsKey(code)) emit(Locale(code));
  }

  final String? Function() _read;
  final void Function(String) _write;

  /// [code] one of [appLanguages], or null for the device's language.
  void set(String? code) {
    if (code != null && !appLanguages.containsKey(code)) return;
    emit(code == null ? null : Locale(code));
    _write(code ?? '');
  }
}