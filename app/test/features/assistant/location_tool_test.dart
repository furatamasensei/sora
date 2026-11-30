import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/assistant/phone_tools/phone_tool.dart';
import 'package:yui_companion/features/assistant/phone_tools/phone_tools.dart';
import 'package:yui_companion/features/assistant/phone_tools/tools/location_tool.dart';

void main() {
  LocationTool tool({bool granted = true, (double, double)? now, (double, double)? last}) =>
      LocationTool(granted: () async => granted, current: () async => now, lastKnown: () async => last);

  test('one fix as "lat,lon", six decimals', () async {
    expect(await tool(now: (-6.9147444, 107.60981)).run(ToolArgs({})), '-6.914744,107.609810');
  });

  test('a timed-out fix falls back to the last known position', () async {
    expect(await tool(last: (1.5, 2.25)).run(ToolArgs({})), '1.500000,2.250000');
  });

  test('no permission: no fix attempted, plain reason', () async {
    final t = LocationTool(granted: () async => false, current: () async => fail('must not ask for a fix'), lastKnown: () async => null);
    await expectLater(t.run(ToolArgs({})), throwsA('izin lokasi belum diberikan'));
  });

  test('nothing at all: plain reason', () async {
    await expectLater(tool().run(ToolArgs({})), throwsA('lokasi tidak tersedia'));
  });

  test('hidden from the model, still runnable by name', () async {
    final tools = PhoneTools([tool(now: (1, 2))]);
    expect(tools.specs, isEmpty);
    expect(await tools.run('lokasi_sekarang', {}), '1.000000,2.000000');
  });
}
