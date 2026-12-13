import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/phone_tools/phone_tool.dart';
import 'package:sora/features/assistant/phone_tools/phone_tools.dart';
import 'package:sora/features/assistant/phone_tools/tools/alarm_tool.dart';
import 'package:sora/features/assistant/phone_tools/tools/call_tool.dart';
import 'package:sora/features/assistant/phone_tools/tools/location_tool.dart';
import 'package:sora/features/assistant/phone_tools/tools/message_tools.dart';
import 'package:sora/features/assistant/phone_tools/tools/music_tools.dart';
import 'package:sora/features/assistant/phone_tools/tools/navigation_tool.dart';

/// A tool that only records that it ran.
class _FakeTool extends PhoneTool {
  _FakeTool({this.permissions = const []});

  @override
  final List<String> permissions;
  bool ran = false;

  @override
  String get name => 'palsu';
  @override
  String get description => 'palsu';
  @override
  Map<String, dynamic> get properties => const {};

  @override
  Future<String> run(ToolArgs args) async {
    ran = true;
    return 'jalan';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a refused gate throws the reason and the tool does not run', () async {
    final tool = _FakeTool(permissions: const ['Telepon', 'Kontak']);
    final asked = <List<String>>[];
    final tools = PhoneTools([tool], gate: (keys) async {
      asked.add(keys);
      return false;
    });

    await expectLater(tools.run('palsu', const <String, dynamic>{}), throwsA(allOf(contains('Telepon'), contains('Kontak'), contains('Perangkat & izin'))));
    expect(asked, [const ['Telepon', 'Kontak']]);
    expect(tool.ran, isFalse);
  });

  test('a granting gate runs the tool', () async {
    final tool = _FakeTool(permissions: const ['Lokasi']);
    final tools = PhoneTools([tool], gate: (_) async => true);

    expect(await tools.run('palsu', const <String, dynamic>{}), 'jalan');
    expect(tool.ran, isTrue);
  });

  test('a tool with no permissions never asks the gate', () async {
    final tool = _FakeTool();
    var asked = 0;
    final tools = PhoneTools([tool], gate: (_) async {
      asked++;
      return false;
    });

    expect(await tools.run('palsu', const <String, dynamic>{}), 'jalan');
    expect(tool.ran, isTrue);
    expect(asked, 0);
  });

  test('permissions per tool (research.md R3, SC-003)', () {
    final expected = <PhoneTool, List<String>>{
      const CallTool(): const ['Telepon', 'Kontak'],
      const ReadMessagesTool(): const ['Baca notifikasi (pesan)'],
      const ReplyMessageTool(): const ['Baca notifikasi (pesan)'],
      LocationTool(): const ['Lokasi'],
      const AlarmTool(): const [],
      const MusicControlTool(): const [],
    };
    for (final MapEntry(key: tool, value: keys) in expected.entries) {
      expect(tool.permissions, keys, reason: tool.name);
    }
  });

  test('every phone tool is English for the model (specs/043)', () {
    const indonesian = [' yang ', ' untuk ', ' dengan ', ' jangan ', ' kalau ', ' pengguna ', ' tidak ', ' sudah ', ' belum ', ' hasil '];
    final tools = <PhoneTool>[
      const NavigationTool(),
      const CallTool(),
      const ReadMessagesTool(),
      const ReplyMessageTool(),
      const AlarmTool(),
      const MusicControlTool(),
      LocationTool(),
      PlayMusicTool(SongSearch(Dio())),
    ];
    const params = {
      'navigate': ['destination', 'mode'],
      'call': ['contact'],
      'read_messages': ['from'],
      'reply_message': ['contact', 'text'],
      'set_alarm': ['time', 'minute', 'label', 'days'],
      'music_control': ['action'],
      'current_location': <String>[],
      'play_music': ['query'],
    };
    for (final tool in tools) {
      expect(tool.properties.keys.toList(), params[tool.name], reason: tool.name);
      final lowered = tool.description.toLowerCase();
      for (final word in indonesian) {
        expect(lowered, isNot(contains(word)), reason: '${tool.name}: $word');
      }
      for (final param in tool.properties.entries) {
        final text = ((param.value as Map)['description'] as String?)?.toLowerCase() ?? '';
        for (final word in indonesian) {
          expect(text, isNot(contains(word)), reason: '${tool.name}.${param.key}: $word');
        }
      }
    }
    expect(tools.map((t) => t.name), ['navigate', 'call', 'read_messages', 'reply_message', 'set_alarm', 'music_control', 'current_location', 'play_music']);
    expect(tools.first.properties['mode']['enum'], ['walk', 'motorcycle', 'car']);
    expect(tools[5].properties['action']['enum'], ['play', 'pause', 'next', 'previous']);
  });

  testWidgets('overlay only while Sora is not in front', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(const NavigationTool().permissions, isEmpty);
    expect(PlayMusicTool(SongSearch(Dio())).permissions, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(const NavigationTool().permissions, ['Tampil di atas app lain']);
    expect(PlayMusicTool(SongSearch(Dio())).permissions, ['Tampil di atas app lain']);
  });
}
