import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/notes_repository.dart';

/// Free-text notes: pinned first, then newest; search in titles and bodies. The editor shares this page's cubit.
class NotesPage extends StatelessWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => NotesCubit(ctx.read<NotesRepository>())..load(),
    child: const _NotesView(),
  );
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
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              TextField(
                onChanged: context.read<NotesCubit>().search,
                decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.search), hintText: 'Cari di catatan'),
              ),
              const SizedBox(height: 8),
              if (s.status == LoadStatus.loading) const LinearProgressIndicator(),
              if (s.status == LoadStatus.failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (s.status == LoadStatus.ready && s.memos.isEmpty)
                const ListTile(title: Text('Belum ada catatan. Tulis di sini, atau minta Sora: "catat ide ini…".')),
              if (s.memos.isNotEmpty && s.shown.isEmpty) const ListTile(title: Text('Tidak ada yang cocok.')),
              for (final e in s.shown)
                ListTile(
                  leading: Icon(e.value.pinned ? TablerIcons.pinFilled : TablerIcons.note),
                  title: Text(e.value.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(e.value.preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => _open(context, e.key),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
