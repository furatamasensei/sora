import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../assistant/engine/capability.dart' show capabilityHint, capabilityLabel;
import '../../assistant/engine/engine.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Devices & permissions, the same page everywhere: every capability this device could have, what it is for, and
/// where it stands (not on this device / switched off / needs permission / ready). Asks only when the user taps.
class PermissionsPage extends StatelessWidget {
  const PermissionsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<EngineCubit, EngineState>(
    builder: (context, st) {
      final engine = context.read<EngineCubit>().engine;
      Future<void> grant(String id) => engine.grant(id);
      final caps = st.capabilities;
      final small = Theme.of(context).textTheme.bodySmall;
      // By id (the language-free key): these two open a system settings screen instead of a dialog, so "all" leaves them to their own button.
      const settingsScreens = {'Baca notifikasi (pesan)', 'Tampil di atas app lain'};
      final missing = [
        for (final c in caps)
          if (c.state == CapState.needsPermission && !settingsScreens.contains(c.id)) c.id,
      ];
      return Scaffold(
        appBar: FadeAppBar(title: Text(context.l10n.permissionsTitle)),
        body: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              Text(context.l10n.permissionsIntro, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 16),
              for (final c in caps)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    switch (c.state) {
                      CapState.ready => TablerIcons.circleCheck,
                      CapState.absent => TablerIcons.circleMinus,
                      _ => TablerIcons.alertCircle,
                    },
                    color: switch (c.state) {
                      CapState.ready => Colors.green,
                      CapState.absent => Colors.grey,
                      _ => Colors.orange,
                    },
                  ),
                  title: Text(capabilityLabel(c.id)),
                  subtitle: Text(switch (c.state) {
                    CapState.absent => context.l10n.permissionsAbsent(capabilityHint(c.id)),
                    CapState.off => context.l10n.permissionsOff(capabilityHint(c.id)),
                    CapState.denied => context.l10n.permissionsDenied(capabilityHint(c.id)),
                    _ => capabilityHint(c.id),
                  }, style: c.state == CapState.ready ? null : small),
                  trailing: c.state == CapState.needsPermission || c.state == CapState.denied
                      ? TextButton(onPressed: () => grant(c.id), child: Text(context.l10n.permissionsAllow))
                      : null,
                ),
              const SizedBox(height: 16),
              if (missing.isNotEmpty)
                FilledButton(
                  onPressed: () async {
                    for (final id in missing) {
                      await grant(id);
                    }
                  },
                  child: Text(context.l10n.permissionsAllowAll),
                ),
              TextButton(onPressed: () => context.canPop() ? context.pop() : context.go('/'), child: Text(context.l10n.permissionsContinue)),
            ],
          ),
        ),
      );
    },
  );
}
