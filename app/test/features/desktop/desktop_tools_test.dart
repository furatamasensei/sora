import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/desktop/desktop_tools.dart';

void main() {
  // spec 043: every name, description and result the model reads is English
  const indonesian = [' yang ', ' untuk ', ' dengan ', ' jangan ', ' kalau ', ' pengguna ', ' tidak ', ' sudah ', ' belum ', ' hasil '];

  void expectEnglish(String text, String what) {
    for (final word in indonesian) {
      expect(text.toLowerCase(), isNot(contains(word)), reason: '$what: $word');
    }
  }

  test('the screen tool keeps its English name and description', () async {
    final tools = await desktopDeviceTools();
    final spec = tools.specs.first['function'] as Map;
    expect(spec['name'], 'look_screen');
    expectEnglish(spec['description'] as String, 'look_screen');
    // no camera here: the camera tools are declared only where one answered
    expect(desktopDeviceToolsImmediate().specs, hasLength(1));
  });

  test('an unknown tool names itself in English', () async {
    final tools = await desktopDeviceTools();
    expect(await tools.run('nope', const {}), (text: 'tool nope does not exist on this computer', image: null));
  });
}
