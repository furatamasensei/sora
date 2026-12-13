import 'package:flutter/services.dart';

import '../phone_tool.dart';

/// ISO weekdays (Monday = 1 … Sunday = 7) → java.util.Calendar numbers (Sunday = 1), as AlarmClock.EXTRA_DAYS wants.
List<int> alarmDays(List<int> isoDays) => isoDays.where((d) => d >= 1 && d <= 7).map((d) => d % 7 + 1).toSet().toList();

/// An alarm in the phone's own Clock app (rings on the lock screen).
class AlarmTool extends PhoneTool {
  const AlarmTool();
  static const _channel = MethodChannel('sora/alarm');

  @override
  String get name => 'set_alarm';
  @override
  String get description => "Set an alarm in the phone's Clock app (it rings even when the phone is locked). For \"wake me at 5\" or \"alarm at 7 every workday\"."; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {
    'time': {'type': 'integer', 'description': 'Hour, 0-23, local time.'},
    'minute': {'type': 'integer', 'description': '0-59.'},
    'label': stringParam('Optional: alarm name.'),
    'days': { // l10n-ignore: tool spec or result for the model
      'type': 'array',
      'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      'description': 'Optional: repeating days, ISO (1 = Monday … 7 = Sunday). Empty = once only.', // l10n-ignore: tool spec or result for the model
    },
  };
  @override
  List<String> get required => const ['time', 'minute'];

  @override
  Future<String> run(ToolArgs a) async {
    final h = (a['time'] as num).toInt(), m = (a['minute'] as num).toInt();
    if (h < 0 || h > 23 || m < 0 || m > 59) throw 'invalid hour or minute'; // l10n-ignore: tool spec or result for the model
    final days = alarmDays(((a['days'] as List?) ?? const []).whereType<num>().map((d) => d.toInt()).toList()); // l10n-ignore: tool spec or result for the model
    try {
      await _channel.invokeMethod('set', {'hour': h, 'minute': m, 'label': a.text('label'), 'days': days});
    } on PlatformException {
      // the phone's answer is a stable code; the model gets a sentence it can act on
      throw 'No clock app on this phone to set the alarm.';
    }
    final hhmm = '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    return 'Alarm $hhmm set${days.isEmpty ? '' : ' (repeating)'} in the Clock app.';
  }
}
