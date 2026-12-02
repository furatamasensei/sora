import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../bloc/glasses_cubit.dart';
import '../data/glasses_repository.dart';

/// The account's glasses: when they were paired, unpairing, and pairing new ones.
class GlassesPage extends StatelessWidget {
  const GlassesPage({super.key});

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (ctx) => GlassesCubit(ctx.read<GlassesRepository>())..load(), child: const _GlassesView());
}

class _GlassesView extends StatelessWidget {
  const _GlassesView();

  Future<void> _unpair(BuildContext context, String id) async {
    final yes = await confirm(
      context,
      title: context.l10n.glassesUnpairTitle,
      body: context.l10n.glassesUnpairBody,
      action: context.l10n.glassesUnpairAction,
    );
    if (yes && context.mounted) await context.read<GlassesCubit>().unpair(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.glassesTitle)),
      body: BlocBuilder<GlassesCubit, GlassesState>(
        builder: (context, s) => Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              if (s.failure != null)
                Text(
                  userError(context.l10n, s.failure!),
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                )
              else if (s.devices == null)
                Text(context.l10n.glassesLoading)
              else if (s.devices!.isEmpty)
                Text(context.l10n.glassesEmpty),
              for (final d in s.devices ?? const <PairedGlasses>[])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(TablerIcons.eyeglass),
                  title: Text(context.l10n.glassesName(d.id)),
                  subtitle: Text(context.l10n.glassesPairedSince(d.pairedOn)),
                  trailing: TextButton(
                    onPressed: () => _unpair(context, d.id),
                    child: Text(context.l10n.glassesUnpairRow),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  await context.push('/glasses/pair');
                  if (context.mounted) await context.read<GlassesCubit>().load();
                },
                child: Text(context.l10n.glassesPairButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
