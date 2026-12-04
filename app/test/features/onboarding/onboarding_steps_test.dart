import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/onboarding/view/onboarding_page.dart';

void main() {
  test('onboarding is the welcome and the last screen only', () {
    // every permission is asked for where it is used (PermissionPage), not before the chat
    expect(onboardingSteps, ['welcome', 'done']);
  });
}
