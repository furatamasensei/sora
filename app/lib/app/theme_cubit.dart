import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../core/prefs.dart';

/// Light, dark or the system's; kept per device like the language (a file, or the page's storage in a browser).
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit({String? Function()? read, void Function(String)? write})
    : _read = read ?? (() => readPref('theme')),
      _write = write ?? ((name) => writePref('theme', name)),
      super(ThemeMode.system) {
    try {
      emit(ThemeMode.values.byName(_read()?.trim() ?? ''));
    } catch (_) {} // nothing saved (or unreadable): the system's
  }

  final String? Function() _read;
  final void Function(String) _write;

  void set(ThemeMode mode) {
    emit(mode);
    _write(mode.name);
  }
}