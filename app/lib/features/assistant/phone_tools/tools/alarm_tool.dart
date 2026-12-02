import 'package:flutter/services.dart';

import '../phone_tool.dart';

/// ISO weekdays (Monday = 1 … Sunday = 7) → java.util.Calendar numbers (Sunday = 1), as AlarmClock.EXTRA_DAYS wants.
List<int> alarmDays(List<int> isoDays) => isoDays.where((d) => d >= 1 && d <= 7).map((d) => d % 7 + 1).toSet().toList();

/// An alarm in the phone's own Clock app (rings on the lock screen).
class AlarmTool extends PhoneTool {
  const AlarmTool();
  static const _channel = MethodChannel('sora/alarm');

  @override
  String get name => 'pasang_alarm';
  @override
  String get description => 'Pasang alarm di app Jam HP (berbunyi walau HP terkunci). Untuk "bangunin aku jam 5", "alarm jam 7 tiap hari kerja".'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {
    'jam': {'type': 'integer', 'description': '0-23, waktu lokal.'},
    'menit': {'type': 'integer', 'description': '0-59.'},
    'label': stringParam('Opsional: nama alarm.'),
    'hari': { // l10n-ignore: tool spec or result for the model
      'type': 'array',
      'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      'description': 'Opsional: hari berulang, ISO (1 = Senin … 7 = Minggu). Kosong = sekali saja.', // l10n-ignore: tool spec or result for the model
    },
  };
  @override
  List<String> get required => const ['jam', 'menit'];

  @override
  Future<String> run(ToolArgs a) async {
    final h = (a['jam'] as num).toInt(), m = (a['menit'] as num).toInt();
    if (h < 0 || h > 23 || m < 0 || m > 59) throw 'jam/menit tidak valid'; // l10n-ignore: tool spec or result for the model
    final days = alarmDays(((a['hari'] as List?) ?? const []).whereType<num>().map((d) => d.toInt()).toList()); // l10n-ignore: tool spec or result for the model
    try {
      await _channel.invokeMethod('set', {'hour': h, 'minute': m, 'label': a.text('label'), 'days': days});
    } on PlatformException {
      // the phone's answer is a stable code; the model gets a sentence it can act on
      throw 'No clock app on this phone to set the alarm.';
    }
    final hhmm = '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    return 'Alarm $hhmm dipasang${days.isEmpty ? '' : ' (berulang)'} di app Jam.';
  }
}
