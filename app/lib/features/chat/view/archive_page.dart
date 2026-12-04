// Archived conversations (stored with `archived: true`): opened, restored or deleted from here. Sora still reads
// them through `sesi_lama`, and the drawer no longer lists them. A page at a time, like the drawer.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/paging.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/chat_cubit.dart';
import '../data/sessions_repository.dart';
import 'session_list.dart' show groupOf;
import 'package:sora/core/widgets/edge_fade.dart';

class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  late final SessionsRepository _repo = context.read<SessionsRepository>();

  /// Already-read archived conversations: the page draws its first frame from these, then the network refreshes it.
  late final Paged<SessionSummary> _paged = Paged<SessionSummary>(
    (cursor) => _repo.page(archived: true, cursor: cursor),
    keyOf: (s) => s.id,
  )..seed(_repo.pageSnapshot(archived: true) ?? const []);

  @override
  void initState() {
    super.initState();
    _paged.more();
  }

  @override
  void dispose() {
    _paged.dispose();
    super.dispose();
  }

  Future<void> _restore(SessionSummary s) async {
    final ok = await _repo.setArchived(s.id, false);
    if (mounted && ok) _paged.keepWhere((x) => x.id != s.id);
  }

  Future<void> _delete(SessionSummary s) async {
    final l = context.l10n;
    final yes = await confirm(
      context,
      title: l.chatSessionDeleteTitle,
      body: l.chatSessionDeleteBody(s.title),
      action: l.chatSessionDelete,
      destructive: true,
    );
    if (!yes || !mounted) return;
    final chat = context.read<ChatCubit>();
    final ok = await _repo.delete(s.id);
    if (!mounted) return;
    if (!ok) {
      toast(context, context.l10n.chatSessionActionFailed);
      return;
    }
    if (chat.state.session == s.id) chat.newChat();
    _paged.keepWhere((x) => x.id != s.id);
  }

  void _open(SessionSummary s) {
    context.read<ChatCubit>().open(s.id);
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: FadeAppBar(title: Text(context.l10n.chatSessionArchive)),
      body: Readable(
        child: RefreshIndicator(
          onRefresh: _paged.refresh,
          child: ListenableBuilder(
            listenable: _paged,
            builder: (context, _) => _paged.items.isEmpty && !_paged.loading
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          context.l10n.chatSessionArchiveEmpty,
                          style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  )
                : PagedListView<SessionSummary>(
                    paged: _paged,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    itemBuilder: (context, s, _) => ListTile(
                      leading: const Icon(TablerIcons.archive),
                      title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(groupOf(s.updated, DateTime.now(), context.l10n)),
                      onTap: () => _open(s),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: context.l10n.chatSessionRestore,
                            icon: const Icon(TablerIcons.restore),
                            onPressed: () => _restore(s),
                          ),
                          IconButton(
                            tooltip: context.l10n.chatSessionDelete,
                            icon: Icon(TablerIcons.trash, color: t.colorScheme.error),
                            onPressed: () => _delete(s),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
