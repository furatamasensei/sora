// The composer's slash commands as the app lists them (names match core/src/slash.rs, where each feature command is
// mapped to the tool Sora must use first; `/baru` is the app's own).
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

class SlashCommand {
  const SlashCommand(this.name, this.line, this.icon, {this.phoneOnly = false, this.app = false});
  final String name;
  final String line;
  final IconData icon;

  /// Only the phone has the tool (calls, messages, music, alarms, navigation).
  final bool phoneOnly;

  /// Done by the app itself, never sent to Sora.
  final bool app;
}

const slashCommands = [
  SlashCommand('catat', 'Catat pemasukan atau pengeluaran', TablerIcons.wallet),
  SlashCommand('todo', 'Tambah ke To-do', TablerIcons.checklist),
  SlashCommand('catatan', 'Simpan ke Catatan', TablerIcons.notes),
  SlashCommand('jadwal', 'Atur acara di Kalender', TablerIcons.calendarEvent),
  SlashCommand('alarm', 'Pasang alarm', TablerIcons.alarm, phoneOnly: true),
  SlashCommand('cari', 'Cari di web', TablerIcons.search),
  SlashCommand('tempat', 'Cari tempat di sekitar', TablerIcons.mapPin),
  SlashCommand('ringkas', 'Ringkas halaman, file, atau teks', TablerIcons.fileText),
  SlashCommand('pesan', 'Balas pesan', TablerIcons.message, phoneOnly: true),
  SlashCommand('telepon', 'Telepon kontak', TablerIcons.phone, phoneOnly: true),
  SlashCommand('putar', 'Putar musik', TablerIcons.music, phoneOnly: true),
  SlashCommand('arah', 'Buka navigasi', TablerIcons.navigation, phoneOnly: true),
  SlashCommand('baru', 'Mulai percakapan baru', TablerIcons.edit, app: true),
];

/// The commands for what follows "/" in the field (empty = all), on this device.
List<SlashCommand> matchingCommands(String query, {required bool phone}) {
  final q = query.toLowerCase();
  return [
    for (final c in slashCommands)
      if ((phone || !c.phoneOnly) && c.name.startsWith(q)) c,
  ];
}
