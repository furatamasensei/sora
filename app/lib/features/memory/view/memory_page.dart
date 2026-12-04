import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/memory_cubit.dart';
import '../data/memory_repository.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Every fact Sora remembers, newest first; a fact can be swiped away or deleted with its icon, and all of them at
/// once from the app bar (asked first).
class MemoryPage extends StatelessWidget {
  const MemoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider(create: (ctx) => MemoryCubit(ctx.read<MemoryRepository>(), l10n: l10n)..load(), child: const _MemoryView());
  }
}

class _MemoryView extends StatefulWidget {
  const _MemoryView();

  @override
  State<_MemoryView> createState() => _MemoryViewState();
}

class _MemoryViewState extends State<_MemoryView> {
  late final _cubit = context.read<MemoryCubit>();

  @override
  void initState() {
    super.initState();
    _cubit.stream.listen((s) {
      final message = s.message;
      if (message != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    });
  }

  Future<void> _deleteAll() async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.memoryDeleteAllTitle),
        content: Text(l.memoryDeleteAllBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.settingsCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.memoryDeleteAll)),
        ],
      ),
    );
    if (ok == true) await _cubit.deleteAll();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    return Scaffold(
      appBar: FadeAppBar(
        title: Text(l.memoryFactsTitle),
        actions: [
          BlocBuilder<MemoryCubit, MemoryState>(
            builder: (context, s) => s.facts.isEmpty
                ? const SizedBox.shrink()
                : IconButton(tooltip: l.memoryDeleteAll, icon: const Icon(TablerIcons.trash), onPressed: _deleteAll),
          ),
        ],
      ),
      body: BlocBuilder<MemoryCubit, MemoryState>(
        builder: (context, s) {
          if (s.status == LoadStatus.loading && s.facts.isEmpty) return const Center(child: CircularProgressIndicator());
          if (s.facts.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(TablerIcons.bulb, size: 48, color: t.colorScheme.onSurfaceVariant),
                    const SizedBox(height: 12),
                    Text(l.memoryEmpty, textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            );
          }
          return Readable(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
              itemCount: s.facts.length,
              itemBuilder: (context, i) {
                final fact = s.facts[i];
                return Dismissible(
                  key: ValueKey(fact.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(color: t.colorScheme.errorContainer, borderRadius: BorderRadius.circular(16)),
                    child: Icon(TablerIcons.trash, color: t.colorScheme.onErrorContainer),
                  ),
                  onDismissed: (_) => _cubit.delete(fact),
                  child: ListTile(
                    title: Text(fact.text),
                    trailing: IconButton(
                      tooltip: l.memoryDelete,
                      icon: const Icon(TablerIcons.trash),
                      onPressed: () => _cubit.delete(fact),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
