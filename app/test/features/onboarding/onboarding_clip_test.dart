import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/onboarding/view/onboarding_page.dart';

void main() {
  test('the spoken clip follows the app language', () {
    expect(onboardingClipAsset('id', 'welcome'), 'assets/onboarding/id/welcome.pcm');
    expect(onboardingClipAsset('ja', 'voice'), 'assets/onboarding/ja/voice.pcm');
    expect(onboardingClipAsset('pt', 'mic'), 'assets/onboarding/pt/mic.pcm');
  });

  test('a language without clips uses English, never another language', () {
    expect(onboardingClipAsset('de', 'welcome'), 'assets/onboarding/en/welcome.pcm');
  });
}
