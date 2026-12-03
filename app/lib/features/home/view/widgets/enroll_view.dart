import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../../ui/voice/orb_size.dart';
import '../../../../ui/voice/orb_with_text.dart';
import '../../../../ui/voice/transcript.dart';
import '../../../../ui/voice/voice_ring.dart';
import '../../../assistant/bloc/engine_cubit.dart';
import '../../../assistant/engine/engine.dart';

/// Mandatory voice setup gets its own page: nothing else until the owner's voice is recorded.
class EnrollView extends StatelessWidget {
  const EnrollView({super.key, required this.state, required this.engine});
  final EngineState state;
  final Engine engine;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final v = state.view!;
    return Scaffold(
      body: SafeArea(
        child: OrbWithText(
          orb: VoiceRing(state: VoiceRingState.listening, level: engine.voiceLevel, size: orbSize(context)),
          children: [
            if (state.showHeard) Transcript(v.heard, v.heardId),
            Text(context.l10n.shellEnrollStep(v.enrollStep, v.enrollTotal), style: t.bodyLarge, textAlign: TextAlign.center),
            Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
            if (v.enrollErrorText.isNotEmpty)
              Text(v.enrollErrorText, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error), textAlign: TextAlign.center),
            if (!v.ear) Text(context.l10n.shellEnrollMic, style: t.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
