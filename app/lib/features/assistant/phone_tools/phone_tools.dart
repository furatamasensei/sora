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
  PhoneTools(this.tools);

  /// Every tool this app has.
  factory PhoneTools.all({Dio? dio}) => PhoneTools([
    const ReadMessagesTool(),
    const ReplyMessageTool(),
    const CallTool(),
    const AlarmTool(),
    PlayMusicTool(SongSearch(dio ?? Dio())),
    const MusicControlTool(),
    const NavigationTool(),
    LocationTool(),
  ]);

  final List<PhoneTool> tools;

  List<Map<String, dynamic>> get specs => [for (final t in tools) if (!t.hidden) t.spec];

  Future<String> run(String name, Map<String, dynamic> args) {
    final tool = tools.where((t) => t.name == name).firstOrNull;
    if (tool == null) throw 'tool $name tidak dikenal di HP'; // l10n-ignore: tool result read by the model
    return tool.run(ToolArgs(args));
  }
}
