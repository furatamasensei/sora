import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/assistant/phone_tools/tools/alarm_tool.dart';

void main() {
  test('alarmDays maps ISO weekdays (Monday = 1) to java.util.Calendar numbers (Sunday = 1)', () {
    expect(alarmDays([1, 5, 7]), [2, 6, 1]);
    expect(alarmDays([6, 4, 3, 2]), [7, 5, 4, 3]);
  });

  test('alarmDays drops out-of-range days and duplicates', () {
    expect(alarmDays([1, 1, 0, 8]), [2]);
    expect(alarmDays([]), isEmpty);
  });
}
