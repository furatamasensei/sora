import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Light, dark or the system's; kept in ~/esp32-checker/theme like the hub's files.
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit({File? file})
    : _file =
          file ??
          File('${Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.'}/esp32-checker/theme'),
      super(ThemeMode.system) {
    try {
      emit(ThemeMode.values.byName(_file.readAsStringSync().trim()));
    } catch (_) {} // no file yet (or unreadable): the system's
  }

  final File _file;

  void set(ThemeMode mode) {
    emit(mode);
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(mode.name);
    } catch (_) {}
  }
}
