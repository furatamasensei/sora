// The drawer's stored conversations, most recently active first and grouped by when ("Hari ini", "Kemarin", ...).
// They come a page at a time (`/sessions/page`): the first page is read again each time the drawer opens, and the
// next one loads as the list is scrolled. Hidden when the list cannot be read (signed out with own API keys, offline).
import 'dart:async';

import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/paging.dart';
import '../../../core/watch_changes.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../l10n/l10n.dart';
import '../../home/view/widgets/home_drawer.dart' show DrawerTile;
import '../bloc/chat_cubit.dart';
import '../data/sessions_repository.dart';

/// Bottom space the list keeps so its last row can clear the edge fade.
const sidebarListBottomPadding = 48.0;

class SessionList extends StatefulWidget {
  const SessionList({super.key, required this.drawer, this.leading = const []});

  final AdvancedDrawerController drawer;

  /// The drawer's own rows above the conversations (its pages), so one lazy list scrolls whole.
  final List<Widget> leading;

  @override
  State<SessionList> createState() => _SessionListState();
}

class _SessionListState extends State<SessionList> {
  late final SessionsRepository _repo = context.read<SessionsRepository>();
  late final Paged<SessionSummary> _paged = Paged<SessionSummary>(
    (cursor) => _repo.page(cursor: cursor),
    keyOf: (s) => s.id,
  )..seed(_repo.pageSnapshot() ?? const []);
  StreamSubscription<void>? _changesSub;
  StreamSubscription<void>? _pageSub;

  @override
  void initState() {
    super.initState();
    _paged.more();
    widget.drawer.addListener(_opened);
    _changesSub = watchChanges(() => _repo.changes, () {
      if (mounted) unawaited(_paged.refresh());
    });
    _pageSub = watchChanges(() => _repo.pageUpdates.where((archived) => !archived), () {
      if (!mounted) return;
      final page = _repo.firstPage();
      if (page != null) _paged.replace(page);
    });
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _pageSub?.cancel();
    widget.drawer.removeListener(_opened);
    _paged.dispose();
    super.dispose();
  }

  // the drawer stays built behind the screen: the first page is read again whenever it opens
  bool _wasOpen = false;
  void _opened() {
    final open = widget.drawer.value.visible;
    if (open && !_wasOpen) _paged.refresh();
    _wasOpen = open;
  }

  /// Archive and Delete, from a long press or the wide window's trailing menu.
  Future<void> _actions(SessionSummary s) async {
    final l = context.l10n;
    final choice = await showAdaptiveSheet<String>(
      context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text(
                s.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheet).textTheme.titleSmall,
              ),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(TablerIcons.archive),
              title: Text(l.chatSessionArchive),
              onTap: () => Navigator.pop(sheet, 'archive'),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(TablerIcons.trash, color: Theme.of(sheet).colorScheme.error),
              title: Text(l.chatSessionDelete, style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'archive') {
      await _archive(s);
    } else {
      await _delete(s);
    }
  }

  Future<void> _archive(SessionSummary s) async {
    // the row leaves at once; a refusal brings the list back from the server
    _paged.keepWhere((x) => x.id != s.id);
    final ok = await _repo.setArchived(s.id, true);
    if (!mounted) return;
    if (!ok) {
      toast(context, context.l10n.chatSessionActionFailed);
      unawaited(_paged.refresh());
      return;
    }
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text(context.l10n.chatSessionArchived),
        // a snackbar with an action stays until dismissed unless told otherwise
        persist: false,
        action: SnackBarAction(label: context.l10n.chatSessionUndo, onPressed: () => _restore(s.id)),
      ),
    );
  }

  Future<void> _restore(String id) async {
    final ok = await _repo.setArchived(id, false);
    if (mounted && ok) await _paged.refresh();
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

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatCubit>();
    final current = context.select((ChatCubit c) => c.state.session);
    final t = Theme.of(context);
    final l = context.l10n;
    final wide = WindowSize.of(context) != WindowSize.compact;
    return PagedListView<SessionSummary>(
      paged: _paged,
      padding: const EdgeInsets.only(bottom: sidebarListBottomPadding),
      leading: widget.leading,
      itemBuilder: (context, s, i) {
        final rows = _paged.items;
        final now = DateTime.now();
        final group = groupOf(s.updated, now, l);
        final first = i == 0 || groupOf(rows[i - 1].updated, now, l) != group;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (first)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Text(
                  group,
                  style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            DrawerTile(
              title: s.title,
              selected: s.id == current,
              onLongPress: () => _actions(s),
              trailing: wide
                  ? PopupMenuButton<String>(
                      icon: const Icon(TablerIcons.dots, size: 18),
                      onSelected: (v) => v == 'archive' ? _archive(s) : _delete(s),
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'archive', child: Text(l.chatSessionArchive)),
                        PopupMenuItem(value: 'delete', child: Text(l.chatSessionDelete)),
                      ],
                    )
                  : null,
              onTap: () {
                chat.open(s.id);
                widget.drawer.hideDrawer();
                // the conversation shows on home (the panel may sit beside another page)
                GoRouter.maybeOf(context)?.go('/');
              },
            ),
          ],
        );
      },
    );
  }
}

/// The heading a conversation last active at `unix` (seconds) goes under.
String groupOf(int unix, DateTime now, AppLocalizations l10n) {
  final d = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return l10n.chatSessionToday;
  if (days == 1) return l10n.chatSessionYesterday;
  if (days < 7) return l10n.chatSessionLast7Days;
  if (days < 30) return l10n.chatSessionLast30Days;
  return l10n.chatSessionOlder;
}
