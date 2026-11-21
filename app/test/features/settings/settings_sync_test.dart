import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yui_companion/features/settings/data/settings_sync_repository.dart';

import '../../support/fake_server.dart';

void main() {
  test('only changed settings are sent', () {
    expect(unsent({'speak': true}, {'speak': true}), isEmpty);
    expect(unsent({'speak': true}, {'speak': false}), {'speak': false});
    expect(unsent({'voiceprint': 'A'}, {'voiceprint': 'B'}), {'voiceprint': 'B'});
  });

  test('a forgotten voiceprint is never sent', () {
    expect(unsent({}, {'voiceprint': ''}), isEmpty);
  });

  test('a save that never reached the server beats the account copy at the next launch', () async {
    SharedPreferences.setMockInitialValues({});
    final server = ScriptedServer((m, p, b) => throw 'offline');
    final repo = SettingsSyncRepository(apiOn(server));
    await repo.push({'voiceprint': 'NEW'});
    await repo.flush();
    // next launch: the PUT still fails, the account still holds the old one
    server.handle = (m, p, b) => m == 'GET' ? (200, {'voiceprint': 'OLD', 'speak': false}) : (503, null);
    expect(await SettingsSyncRepository(apiOn(server)).pull(), {'voiceprint': 'NEW', 'speak': false});
    // back online: it is sent, and nothing is left waiting
    final sent = <Object?>[];
    server.handle = (m, p, b) {
      if (m == 'PUT') sent.add(b);
      return m == 'GET' ? (200, {'voiceprint': 'NEW'}) : (200, b);
    };
    await SettingsSyncRepository(apiOn(server)).pull();
    expect(sent, [
      {'voiceprint': 'NEW'},
    ]);
    expect((await SharedPreferences.getInstance()).getString('settings_unsent'), anyOf(isNull, '{}'));
  });
}
