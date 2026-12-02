import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// The app's languages, each named in itself (shown as is in every language). `pt` is Brazilian Portuguese.
const appLanguages = {
  'en': 'English (US)',
  'ja': '日本語',
  'pt': 'Português (Brasil)',
  'id': 'Bahasa Indonesia',
};

/// The language the user picked, or null for the device's (Flutter then falls back to English when unsupported).
/// Kept per device next to the theme, in ~/esp32-checker/locale.
class LocaleCubit extends Cubit<Locale?> {
  LocaleCubit({File? file})
    : _file =
          file ??
          File('${Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.'}/esp32-checker/locale'),
      super(null) {
    try {
      final code = _file.readAsStringSync().trim();
      if (appLanguages.containsKey(code)) emit(Locale(code));
    } catch (_) {} // no file yet (or unreadable): the device's
  }

  final File _file;

  /// [code] one of [appLanguages], or null for the device's language.
  void set(String? code) {
    if (code != null && !appLanguages.containsKey(code)) return;
    emit(code == null ? null : Locale(code));
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(code ?? '');
    } catch (_) {}
  }
}
