import 'package:flutter_bloc/flutter_bloc.dart';

import '../core/prefs.dart';

/// The day a week starts on, 0 Sunday to 6 Saturday (as [MaterialLocalizations.firstDayOfWeekIndex] counts), or null
/// for the language's own; kept per device like the theme.
class WeekStartCubit extends Cubit<int?> {
  WeekStartCubit({String? Function()? read, void Function(String)? write})
    : _read = read ?? (() => readPref('week_start')),
      _write = write ?? ((v) => writePref('week_start', v)),
      super(null) {
    final day = int.tryParse(_read()?.trim() ?? '');
    if (day != null && day >= 0 && day <= 6) emit(day);
  }

  final String? Function() _read;
  final void Function(String) _write;

  void set(int? day) {
    emit(day);
    _write(day == null ? '' : '$day');
  }
}
