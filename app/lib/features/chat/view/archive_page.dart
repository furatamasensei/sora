// Archived conversations (stored with `archived: true`): opened, restored or deleted from here. Sora still reads
// them through `sesi_lama`, and the drawer no longer lists them. A page at a time, like the drawer.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/paging.dart';
import '../../../core/watch_changes.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/chat_cubit.dart';
import '../data/sessions_repository.dart';
import '../../home/view/widgets/home_drawer.dart' show DrawerTile;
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
  StreamSubscription<void>? _changesSub;
  StreamSubscription<void>? _pageSub;

  @override
  void initState() {
    super.initState();
    _paged.more();
    _changesSub = watchChanges(() => _repo.changes, () {
      if (mounted) unawaited(_paged.refresh());
    });
    _pageSub = watchChanges(() => _repo.pageUpdates.where((archived) => archived), () {
      if (!mounted) return;
      final page = _repo.firstPage(archived: true);
      if (page != null) _paged.replace(page);
    });
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _pageSub?.cancel();
    _paged.dispose();
    super.dispose();
  }

  /// The row leaves at once; a refusal brings the list back from the server.
  Future<void> _restore(SessionSummary s) async {
    _paged.keepWhere((x) => x.id != s.id);
    final ok = await _repo.setArchived(s.id, false);
    if (!mounted || ok) return;
    toast(context, context.l10n.chatSessionActionFailed);
    unawaited(_paged.refresh());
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
    _paged.keepWhere((x) => x.id != s.id);
    final ok = await _repo.delete(s.id);
    if (!mounted) return;
    if (!ok) {
      toast(context, context.l10n.chatSessionActionFailed);
      unawaited(_paged.refresh());
      return;
    }
    if (chat.state.session == s.id) chat.newChat();
  }

  void _open(SessionSummary s) {
    context.read<ChatCubit>().open(s.id);
    context.go('/');
  }

  /// Restore and Delete, the drawer's sheet look.
  Future<void> _actions(SessionSummary s) async {
    final l = context.l10n;
    final choice = await showAdaptiveSheet<String>(
      context,
      builder: (sheet) {
        final error = Theme.of(sheet).colorScheme.error;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(sheet).textTheme.titleSmall),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: const Icon(TablerIcons.restore),
                title: Text(l.chatSessionRestore),
                onTap: () => Navigator.pop(sheet, 'restore'),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: Icon(TablerIcons.trash, color: error),
                title: Text(l.chatSessionDelete, style: TextStyle(color: error)),
                onTap: () => Navigator.pop(sheet, 'delete'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    choice == 'restore' ? await _restore(s) : await _delete(s);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: FadeAppBar(title: Text(l.chatSessionArchive)),
      body: Readable(
        child: RefreshIndicator(
          onRefresh: () => _paged.refresh(loader: () => _repo.page(archived: true, force: true)),
          child: ListenableBuilder(
            listenable: _paged,
            builder: (context, _) {
              if (_paged.items.isEmpty && !_paged.loading) {
                return ListView(
                  children: [
                    EmptyState(icon: TablerIcons.archive, title: l.chatSessionArchiveEmpty, body: l.chatSessionArchiveEmptyBody),
                  ],
                );
              }
              final now = DateTime.now();
              final rows = _paged.items;
              String group(int i) => groupOf(rows[i].updated, now, l);
              final muted = Theme.of(context).colorScheme.onSurfaceVariant;
              return PagedListView<SessionSummary>(
                paged: _paged,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 32),
                // the drawer's own rows: a date heading where a group starts, then each conversation's title
                itemBuilder: (context, s, i) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (i == 0 || group(i - 1) != group(i))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
                        child: Text(group(i), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: muted)),
                      ),
                    DrawerTile(
                      title: s.title,
                      onTap: () => _open(s),
                      onLongPress: () => _actions(s),
                      trailing: IconButton(
                        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                        icon: const Icon(TablerIcons.dots, size: 18),
                        onPressed: () => _actions(s),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
