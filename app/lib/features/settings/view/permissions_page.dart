import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/readable.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../assistant/engine/engine.dart';

/// Devices & permissions, the same page everywhere: every capability this device could have, what it is for, and
/// where it stands (not on this device / switched off / needs permission / ready). Asks only when the user taps.
class PermissionsPage extends StatelessWidget {
  const PermissionsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<EngineCubit, EngineState>(
    builder: (context, st) {
      final engine = context.read<EngineCubit>().engine;
      Future<void> grant(String name) => engine.grant(name);
      final caps = st.capabilities;
      final small = Theme.of(context).textTheme.bodySmall;
      // These two open a system settings screen instead of a dialog, so "all" leaves them to their own button.
      const settingsScreens = {'Baca notifikasi (pesan)', 'Tampil di atas app lain'};
      final missing = [
        for (final c in caps)
          if (c.state == CapState.needsPermission && !settingsScreens.contains(c.name)) c.name,
      ];
      return Scaffold(
        appBar: AppBar(title: const Text('Perangkat & izin')),
        body: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              Text(
                'Yang dipakai Sora di perangkat ini. Yang tidak ada atau tidak diizinkan hanya mematikan fitur terkait.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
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
                  title: Text(c.name),
                  subtitle: Text(switch (c.state) {
                    CapState.absent => 'Tidak ada di perangkat ini. ${c.why}',
                    CapState.off => 'Mati: nyalakan di pengaturan perangkat. ${c.why}',
                    CapState.denied => 'Ditolak: izinkan di pengaturan perangkat. ${c.why}',
                    _ => c.why,
                  }, style: c.state == CapState.ready ? null : small),
                  trailing: c.state == CapState.needsPermission || c.state == CapState.denied
                      ? TextButton(onPressed: () => grant(c.name), child: const Text('Izinkan'))
                      : null,
                ),
              const SizedBox(height: 16),
              if (missing.isNotEmpty)
                FilledButton(
                  onPressed: () async {
                    for (final name in missing) {
                      await grant(name);
                    }
                  },
                  child: const Text('Izinkan semua'),
                ),
              TextButton(onPressed: () => context.pop(), child: const Text('Lanjut')),
            ],
          ),
        ),
      );
    },
  );
}
