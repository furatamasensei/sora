import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart' show phoneCapabilities;
import 'package:sora/features/onboarding/view/onboarding_page.dart';
import 'package:sora/l10n/l10n.dart';

void main() {
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  test('onboarding asks for the phone permissions in order', () {
    // what the phone engine reports before anything is granted
    final missing = [
      for (final c in phoneCapabilities({'Mikrofon': false, 'Lokasi': false}))
        if (c.state == CapState.needsPermission || c.state == CapState.denied) c.name,
    ];
    expect(
      onboardingSteps(missing: missing, permissionsOnly: false, android: true),
      ['welcome', 'info', 'Mikrofon', 'Lokasi', 'assistant', 'voice', 'done'],
    );
  });
}
