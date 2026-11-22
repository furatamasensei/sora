import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';
import '../data/note_markdown.dart';
import 'widgets/note_image.dart';
import '../data/notes_repository.dart';

/// Free-text notes: pinned first, then newest. The editor shares this page's cubit.
class NotesPage extends StatelessWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(create: (ctx) => NotesCubit(ctx.read<NotesRepository>())..load(), child: const _NotesView());
}

class _NotesView extends StatelessWidget {
  const _NotesView();

  /// The editor gets this page's cubit, so its save shows here at once.
  void _open(BuildContext context, String? id) {
    final cubit = context.read<NotesCubit>();
    context.push('/notes/edit', extra: (cubit: cubit, id: id ?? cubit.newId()));
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<NotesCubit, NotesState>(
    listenWhen: (a, b) => a.messageId != b.messageId,
    listener: (context, s) => s.message == null ? null : toast(context, s.message!),
    builder: (context, s) => Scaffold(
      appBar: AppBar(title: const Text('Catatan')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Catatan baru',
        onPressed: () => _open(context, null),
        child: const Icon(TablerIcons.pencilPlus),
      ),
      body: RefreshIndicator(
        onRefresh: context.read<NotesCubit>().load,
        child: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              if (s.status == LoadStatus.failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (s.status == LoadStatus.ready && s.memos.isEmpty)
                const ListTile(title: Text('Belum ada catatan. Tulis di sini, atau minta Sora: "catat ide ini…".')),
              // masonry: two columns, notes dealt left, right, left… so the order reads across
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final col in [0, 1]) ...[
                    if (col == 1) const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        children: [
                          for (final (i, e) in s.shown.indexed)
                            if (i % 2 == col)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _NoteCard(memo: e.value, onTap: () => _open(context, e.key)),
                              ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// One note in the grid, in the to-do item's card: heading, then the body up to a few lines; a pin when pinned.
class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.memo, required this.onTap});
  final Memo memo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // the first image as the card's cover
            if (noteImages(memo.body).firstOrNull case final src?) NoteImage(src, height: 140),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(markdownToPlain(memo.heading), maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                      ),
                      if (memo.pinned)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Icon(TablerIcons.pinFilled, size: 16, color: scheme.primary),
                        ),
                    ],
                  ),
                  if (memo.preview.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text.rich(
                      markdownToSpan(memo.preview, link: scheme.primary),
                      maxLines: 8,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
