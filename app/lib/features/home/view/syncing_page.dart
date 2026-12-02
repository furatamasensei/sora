import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/voice/orb_size.dart';
import '../../../ui/voice/orb_with_text.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';

/// The account was already set up on another device: no onboarding, just this while it is applied.
class SyncingPage extends StatelessWidget {
  const SyncingPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: OrbWithText(
        orb: VoiceRing(
          state: VoiceRingState.processing,
          level: context.read<EngineCubit>().engine.voiceLevel,
          size: orbSize(context),
        ),
        children: [
          Text(context.l10n.shellSyncing, style: Theme.of(context).textTheme.bodyLarge, textAlign: TextAlign.center),
          SizedBox(
            width: 220,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: const LinearProgressIndicator(minHeight: 3),
            ),
          ),
        ],
      ),
    ),
  );
}
