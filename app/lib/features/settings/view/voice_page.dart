// The owner's voice on its own page: what it is for, whether it is recorded, and recording it (again) or forgetting it.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/edge_fade.dart';
import '../../../core/widgets/group_card.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';

class VoicePage extends StatelessWidget {
  const VoicePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    return Scaffold(
      appBar: FadeAppBar(title: Text(l.settingsGroupOwnerVoice)),
      body: BlocBuilder<EngineCubit, EngineState>(
        buildWhen: (a, b) =>
            a.view?.voice != b.view?.voice || a.view?.enrollStep != b.view?.enrollStep || a.view?.aiMissing != b.view?.aiMissing,
        builder: (context, st) {
          final engine = context.read<EngineCubit>().engine;
          final v = st.view;
          final recorded = v != null && v.voice >= 0;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                  child: Text(l.settingsVoiceAbout, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ),
                GroupCard(
                  children: [
                    ListTile(
                      leading: Icon(recorded ? TablerIcons.userCheck : TablerIcons.user),
                      title: Text(recorded ? l.settingsVoiceRecorded : l.settingsVoiceMissing),
                      subtitle: Text(recorded ? l.settingsVoiceRecordedWhy : l.settingsVoiceMissingWhy),
                    ),
                    ListTile(
                      leading: const Icon(TablerIcons.microphone),
                      title: Text(recorded ? l.settingsVoiceRerecord : l.settingsVoiceRecord),
                      enabled: v != null && v.enrollStep == 0 && v.aiMissing.isEmpty,
                      onTap: () async {
                        // recording needs the mic: asked for now, not before
                        if (!await engine.ensureMic() || !context.mounted) return;
                        engine.startEnroll();
                        // home, where the setup page takes over
                        context.go('/');
                      },
                    ),
                    if (recorded)
                      ListTile(
                        leading: Icon(TablerIcons.trash, color: t.colorScheme.error),
                        title: Text(l.settingsVoiceForget, style: TextStyle(color: t.colorScheme.error)),
                        onTap: () => _forget(context, engine.forgetVoice),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Forgetting the voice restarts the mandatory setup on the home page: asked first.
  static Future<void> _forget(BuildContext context, VoidCallback forget) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.l10n.settingsForgetTitle),
        content: Text(c.l10n.settingsForgetBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.l10n.settingsCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.l10n.settingsForgetConfirm)),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      forget();
      context.go('/');
    }
  }
}
