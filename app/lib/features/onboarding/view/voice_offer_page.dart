// The first time voice mode is used on this install: Sora offers to learn the owner's voice, once. Recording stays
// available in Settings, so "Later" loses nothing.
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'onboarding_frame.dart';

/// Whether the offer was already shown on this install (per install: the voiceprint is per account).
const voiceOfferedPref = 'voice_offered';

/// Offers the voice recording the first time voice mode is used here: null when it is not due (a voiceprint already,
/// or offered before), else what the user picked (true = record now).
Future<bool?> offerVoiceRecording(BuildContext context, Engine engine) async {
  final v = engine.view;
  final prefs = await SharedPreferences.getInstance();
  if (v == null || v.voice >= 0 || prefs.getBool(voiceOfferedPref) == true) return null;
  await prefs.setBool(voiceOfferedPref, true); // either answer: never offered again
  if (!context.mounted) return null;
  return Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const VoiceOfferPage()));
}

/// The offer itself, in the onboarding's frame.
class VoiceOfferPage extends StatelessWidget {
  const VoiceOfferPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    return PopScope(
      canPop: false, // it closes with an answer: the pref is already set
      child: OnboardingFrame(
        pageKey: 'voice',
        body: onboardingPage(
          t,
          title: l.voiceOfferTitle,
          body: Text(l.voiceOfferBody, textAlign: TextAlign.center, style: t.bodyLarge),
          actions: [
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l.voiceOfferRecord)),
            ),
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.voiceOfferLater)),
          ],
        ),
      ),
    );
  }
}
