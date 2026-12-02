import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart' show AvailabilityState;
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart' show phoneCapabilities;
import 'package:sora/features/onboarding/view/onboarding_page.dart';
import 'package:sora/l10n/l10n.dart';

void main() {
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  test('the glasses are off sale: onboarding asks for no Bluetooth and shows no glasses step', () {
    // what the phone engine reports before anything is granted
    final missing = [
      for (final c in withoutGlasses(phoneCapabilities({'Mikrofon': false, 'Bluetooth': false}, AvailabilityState.poweredOn)))
        if (c.state == CapState.needsPermission || c.state == CapState.denied) c.name,
    ];
    expect(
      onboardingSteps(missing: missing, permissionsOnly: false, android: true),
      ['welcome', 'info', 'Mikrofon', 'assistant', 'voice', 'done'],
    );
  });
}
