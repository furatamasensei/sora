// What this phone adds to Sora: messages, calls, alarms, music, navigation. Adding one is adding a [PhoneTool].
import 'package:dio/dio.dart';

import 'phone_tool.dart';
import 'tools/alarm_tool.dart';
import 'tools/call_tool.dart';
import 'tools/location_tool.dart';
import 'tools/message_tools.dart';
import 'tools/music_tools.dart';
import 'tools/navigation_tool.dart';

class PhoneTools {
  PhoneTools(this.tools, {this.gate});

  /// Every tool this app has; [gate] asks for the permissions a tool needs before it runs.
  factory PhoneTools.all({Dio? dio, Future<bool> Function(List<String> keys)? gate}) => PhoneTools([
    const ReadMessagesTool(),
    const ReplyMessageTool(),
    const CallTool(),
    const AlarmTool(),
    PlayMusicTool(SongSearch(dio ?? Dio())),
    const MusicControlTool(),
    const NavigationTool(),
    LocationTool(),
  ], gate: gate);

  final List<PhoneTool> tools;

  /// Asks for a tool's permissions (the engine's `ensure`); missing or refused → the tool does not run.
  final Future<bool> Function(List<String> keys)? gate;

  List<Map<String, dynamic>> get specs => [for (final t in tools) if (!t.hidden) t.spec];

  Future<String> run(String name, Map<String, dynamic> args) async {
    final tool = tools.where((t) => t.name == name).firstOrNull;
    if (tool == null) throw 'tool $name is unknown on this phone'; // l10n-ignore: tool result read by the model
    final keys = tool.permissions;
    if (keys.isNotEmpty && gate != null && !await gate!(keys)) {
      throw 'izin ${keys.join(' dan ')} belum diberikan, izinkan di Perangkat & izin'; // l10n-ignore: tool result read by the model
    }
    return tool.run(ToolArgs(args));
  }
}
