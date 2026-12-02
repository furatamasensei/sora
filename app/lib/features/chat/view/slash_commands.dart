// The composer's slash commands as the app lists them (names match core/src/slash.rs, where each feature command is
// mapped to the tool Sora must use first; `/baru` is the app's own).
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';

class SlashCommand {
  const SlashCommand(this.name, this.icon, {this.phoneOnly = false, this.app = false});
  final String name;
  final IconData icon;

  /// Only the phone has the tool (calls, messages, music, alarms, navigation).
  final bool phoneOnly;

  /// Done by the app itself, never sent to Sora.
  final bool app;

  /// The one-line hint under the command in the list (/baru is the app's own, done on the spot).
  String hint(AppLocalizations l) => switch (name) {
    'catat' => l.chatCmdRecord,
    'todo' => l.chatCmdTodo,
    'catatan' => l.chatCmdNote, // l10n-ignore: slash command word typed to Sora, not a label
    'jadwal' => l.chatCmdSchedule,
    'alarm' => l.chatCmdAlarm,
    'cari' => l.chatCmdSearch,
    'tempat' => l.chatCmdPlace,
    'ringkas' => l.chatCmdSummarize,
    'pesan' => l.chatCmdMessage,
    'telepon' => l.chatCmdCall,
    'putar' => l.chatCmdMusic,
    'arah' => l.chatCmdNavigate,
    _ => l.chatCmdNew,
  };
}

const slashCommands = [
  SlashCommand('catat', TablerIcons.wallet),
  SlashCommand('todo', TablerIcons.checklist),
  SlashCommand('catatan', TablerIcons.notes), // l10n-ignore: slash command word typed to Sora, not a label
  SlashCommand('jadwal', TablerIcons.calendarEvent),
  SlashCommand('alarm', TablerIcons.alarm, phoneOnly: true),
  SlashCommand('cari', TablerIcons.search),
  SlashCommand('tempat', TablerIcons.mapPin),
  SlashCommand('ringkas', TablerIcons.fileText),
  SlashCommand('pesan', TablerIcons.message, phoneOnly: true),
  SlashCommand('telepon', TablerIcons.phone, phoneOnly: true),
  SlashCommand('putar', TablerIcons.music, phoneOnly: true),
  SlashCommand('arah', TablerIcons.navigation, phoneOnly: true),
  SlashCommand('baru', TablerIcons.edit, app: true),
];

/// The commands for what follows "/" in the field (empty = all), on this device.
List<SlashCommand> matchingCommands(String query, {required bool phone}) {
  final q = query.toLowerCase();
  return [
    for (final c in slashCommands)
      if ((phone || !c.phoneOnly) && c.name.startsWith(q)) c,
  ];
}
