import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yui_companion/settings_sync.dart';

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
    Future<(int, dynamic)> offline(String m, String p, {Object? body}) async => throw 'offline';
    await pushSettings({'voiceprint': 'NEW'}, call: offline);
    await flushSettings(call: offline);
    // next launch: the PUT still fails, the account still holds the old one
    Future<(int, dynamic)> stale(String m, String p, {Object? body}) async =>
        m == 'GET' ? (200, {'voiceprint': 'OLD', 'speak': false}) : (503, null);
    expect(await pullSettings(call: stale), {'voiceprint': 'NEW', 'speak': false});
    // back online: it is sent, and nothing is left waiting
    final sent = <Object?>[];
    Future<(int, dynamic)> online(String m, String p, {Object? body}) async {
      if (m == 'PUT') sent.add(body);
      return m == 'GET' ? (200, {'voiceprint': 'NEW'}) : (200, body);
    }
    await pullSettings(call: online);
    expect(sent, [{'voiceprint': 'NEW'}]);
    expect((await SharedPreferences.getInstance()).getString('settings_unsent'), anyOf(isNull, '{}'));
  });
}
