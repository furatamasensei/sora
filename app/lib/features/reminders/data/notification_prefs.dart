// How the phone's reminder notifications behave, chosen in Settings and kept on this device: each kind on or off,
// the morning hour for things with no time of their own, and quiet (no sound, no pop-up) or not.
import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../../../core/prefs.dart';

class NotificationPrefs {
  const NotificationPrefs._();

  static bool get todo => readPref('notify_todo') != 'off';
  static set todo(bool on) => writePref('notify_todo', on ? 'on' : 'off');

  static bool get debts => readPref('notify_debts') != 'off';
  static set debts(bool on) => writePref('notify_debts', on ? 'on' : 'off');

  /// Quiet unless turned off: the reminders were felt as too pushy with sound and a pop-up.
  static bool get quiet => readPref('notify_quiet') != 'off';
  static set quiet(bool on) => writePref('notify_quiet', on ? 'on' : 'off');

  /// When an all-day to-do or a due debt is said (default 08:00).
  static TimeOfDay get morning {
    final parts = (readPref('notify_morning') ?? '').split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return const TimeOfDay(hour: 8, minute: 0);
    return TimeOfDay(hour: h, minute: m);
  }

  static set morning(TimeOfDay t) => writePref('notify_morning', '${t.hour}:${t.minute}');

  static Duration get morningOffset => Duration(hours: morning.hour, minutes: morning.minute);
}
