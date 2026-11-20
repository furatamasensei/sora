import 'package:flutter_test/flutter_test.dart';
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
}
