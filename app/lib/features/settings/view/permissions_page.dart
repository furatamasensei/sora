import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/group_card.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../assistant/engine/engine.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Devices & permissions, the same page everywhere: every capability this device could have, what it is for, and
/// where it stands (not on this device / switched off / needs permission / ready). Asks only when the user taps.
class PermissionsPage extends StatelessWidget {
  const PermissionsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<EngineCubit, EngineState>(
    // only the capabilities: the engine's other publishes (many a second) would rebuild the list mid-scroll
    buildWhen: (a, b) => !listEquals([for (final c in a.capabilities) (c.id, c.state)], [for (final c in b.capabilities) (c.id, c.state)]),
    builder: (context, st) {
      final engine = context.read<EngineCubit>().engine;
      Future<void> grant(String id) => engine.grant(id);
      final caps = st.capabilities;
      // By id (the language-free key): these two open a system settings screen instead of a dialog, so "all" leaves them to their own button.
      const settingsScreens = {'Baca notifikasi (pesan)', 'Tampil di atas app lain'};
      final missing = [
        for (final c in caps)
          if (c.state == CapState.needsPermission && !settingsScreens.contains(c.id)) c.id,
      ];
      final t = Theme.of(context);
      return Scaffold(
        appBar: FadeAppBar(title: Text(context.l10n.permissionsTitle)),
        body: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                child: Text(context.l10n.permissionsIntro, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
              // what is missing can be allowed in one go, before the list
              if (missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: FilledButton(
                    onPressed: () async {
                      for (final id in missing) {
                        await grant(id);
                      }
                    },
                    child: Text(context.l10n.permissionsAllowAll),
                  ),
                ),
              GroupCard(
                children: [
                  for (final c in caps)
                    ListTile(
                      leading: Icon(
                        switch (c.state) {
                          CapState.ready => TablerIcons.circleCheck,
                          CapState.absent => TablerIcons.circleMinus,
                          _ => TablerIcons.alertCircle,
                        },
                        color: switch (c.state) {
                          CapState.ready => t.colorScheme.primary,
                          CapState.absent => t.colorScheme.onSurfaceVariant,
                          _ => t.colorScheme.error,
                        },
                      ),
                      title: Text(capabilityLabel(c.id)),
                      subtitle: Text(switch (c.state) {
                        CapState.absent => context.l10n.permissionsAbsent(capabilityHint(c.id)),
                        CapState.off => context.l10n.permissionsOff(capabilityHint(c.id)),
                        CapState.denied => context.l10n.permissionsDenied(capabilityHint(c.id)),
                        _ => capabilityHint(c.id),
                      }),
                      trailing: c.state == CapState.needsPermission || c.state == CapState.denied
                          ? FilledButton.tonal(onPressed: () => grant(c.id), child: Text(context.l10n.permissionsAllow))
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
