import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/glasses_cubit.dart';
import '../data/glasses_repository.dart';

/// The account's glasses: when they were paired, unpairing, and pairing new ones.
class GlassesPage extends StatelessWidget {
  const GlassesPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => GlassesCubit(ctx.read<GlassesRepository>())..load(),
    child: const _GlassesView(),
  );
}

class _GlassesView extends StatelessWidget {
  const _GlassesView();

  Future<void> _unpair(BuildContext context, String id) async {
    final yes = await confirm(
      context,
      title: 'Lepas pasangan?',
      body: 'Kacamata ini lupa WiFi dan akunmu, lalu perlu dipasangkan lagi.',
      action: 'Lepas',
    );
    if (yes && context.mounted) await context.read<GlassesCubit>().unpair(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Kacamata')),
      body: BlocBuilder<GlassesCubit, GlassesState>(
        builder: (context, s) => Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              if (s.error.isNotEmpty)
                Text(s.error, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error))
              else if (s.devices == null)
                const Text('Memuat…')
              else if (s.devices!.isEmpty)
                const Text('Belum ada kacamata'),
              for (final d in s.devices ?? const <PairedGlasses>[])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(TablerIcons.eyeglass),
                  title: Text('Kacamata ${d.id}'),
                  subtitle: Text('Tersambung sejak ${d.pairedDate}'),
                  trailing: TextButton(onPressed: () => _unpair(context, d.id), child: const Text('Lepas pasangan')),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  await context.push('/glasses/pair');
                  if (context.mounted) await context.read<GlassesCubit>().load();
                },
                child: const Text('Pasangkan kacamata'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
