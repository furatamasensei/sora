import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_expandable_fab/flutter_expandable_fab.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/theme.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
import '../../../l10n/l10n.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';
import '../data/note_markdown.dart';
import '../../todo/view/widgets/tag_chip.dart' show tagColor;
import 'widgets/folder_card.dart';
import 'widgets/folder_picker.dart';
import 'widgets/note_drag.dart';
import 'widgets/note_image.dart';
import 'package:intl/intl.dart';
import '../data/notes_repository.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Free-text notes: pinned first, then newest. The editor shares this page's cubit.
class NotesPage extends StatelessWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Read here: a provider's create runs inside a child's initState, where an inherited lookup that listens throws.
    final l10n = context.l10n;
    return BlocProvider(create: (ctx) => NotesCubit(ctx.read<NotesRepository>(), l10n: l10n)..load(), child: const _NotesView());
  }
}

class _NotesView extends StatefulWidget {
  const _NotesView();

  @override
  State<_NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends State<_NotesView> {
  late final NotesCubit _cubit = context.read<NotesCubit>();

  /// Where each card sat, per folder level (and search results), so a re-flow slides cards from there.
  final _positions = <String?, Map<String, Offset>>{};

  final _fab = GlobalKey<ExpandableFabState>();

  /// The app bar's search field, while searching.
  TextEditingController? _search;

  void _startSearch() => setState(() => _search = TextEditingController());

  void _endSearch() {
    _search?.dispose();
    setState(() => _search = null);
    _cubit.search('');
  }

  @override
  void dispose() {
    _search?.dispose();
    super.dispose();
  }

  /// The add button's choices close it first.
  void _fabDo(VoidCallback act) {
    _fab.currentState?.toggle();
    act();
  }

  /// The editor gets this page's cubit, so its save shows here at once.
  void _open(String? id) => context.push('/notes/edit', extra: (cubit: _cubit, id: id ?? _cubit.newId()));

  void _up() => _cubit.open(_cubit.state.path(_cubit.state.folder).reversed.skip(1).firstOrNull?.key);

  /// A dragged card dropped on `target`: into it when a folder, else both notes into a new folder (named next).
  Future<void> _drop(String dragged, String target) async {
    final s = _cubit.state;
    if (s.memos[target]?.folder == true) return _cubit.move([dragged], target);
    final id = await _cubit.createFolder(context.l10n.notesNewFolder, [target, dragged]);
    if (!mounted || !_cubit.state.memos.containsKey(id)) return;
    final name = await askText(
      context,
      title: context.l10n.notesFolderName,
      action: context.l10n.notesSave,
      initial: context.l10n.notesNewFolder,
    );
    if (name != null && name.trim().isNotEmpty) await _cubit.rename(id, name.trim());
  }

  bool _accepts(String dragged, String target) {
    final s = _cubit.state;
    final t = s.memos[target];
    if (t == null) return false;
    if (t.folder) return s.canMove(dragged, target);
    return s.memos[dragged]?.folder == false; // a note onto a note makes a folder
  }

  Future<void> _newFolder() async {
    final name = await askText(
      context,
      title: context.l10n.notesNewFolder,
      action: context.l10n.notesCreate,
      initial: context.l10n.notesNewFolder,
    );
    if (name != null && name.trim().isNotEmpty) await _cubit.createFolder(name.trim(), const []);
  }

  Future<void> _moveTo(String id) async {
    final s = _cubit.state;
    final m = s.memos[id]!;
    final to = await pickFolder(context, s, moving: m.folder ? id : null, current: s.parentOf(m));
    if (to != null) await _cubit.move([id], to.$1);
  }

  List<CardAction> _actions(String id) {
    final m = _cubit.state.memos[id];
    if (m == null) return const [];
    if (m.folder) {
      return [
        (icon: TablerIcons.folderOpen, label: context.l10n.notesOpen, onTap: () => _cubit.open(id), danger: false),
        (
          icon: TablerIcons.pencil,
          label: context.l10n.notesRename,
          danger: false,
          onTap: () async {
            final name = await askText(
              context,
              title: context.l10n.notesRename,
              action: context.l10n.notesSave,
              initial: m.title,
            );
            if (name != null && name.trim().isNotEmpty) await _cubit.rename(id, name.trim());
          },
        ),
        (
          icon: m.pinned ? TablerIcons.starOff : TablerIcons.star,
          label: m.pinned ? context.l10n.notesUnstar : context.l10n.notesStar,
          danger: false,
          onTap: () => _cubit.star(id, !m.pinned),
        ),
        (
          icon: TablerIcons.palette,
          label: context.l10n.notesColor,
          danger: false,
          onTap: () async {
            final c = await pickColor(context, m.color);
            if (c != null) await _cubit.setColor(id, c.$1);
          },
        ),
        (icon: TablerIcons.folderSymlink, label: context.l10n.notesMoveTo, onTap: () => _moveTo(id), danger: false),
        (
          icon: TablerIcons.trash,
          label: context.l10n.notesDelete,
          danger: true,
          onTap: () async {
            final ok = await confirm(
              context,
              title: context.l10n.notesDeleteFolderTitle,
              body: context.l10n.notesDeleteFolderBody,
              action: context.l10n.notesDelete,
            );
            if (ok) await _cubit.deleteFolder(id);
          },
        ),
      ];
    }
    return [
      (icon: TablerIcons.fileText, label: context.l10n.notesOpen, onTap: () => _open(id), danger: false),
      (
        icon: m.pinned ? TablerIcons.pinnedOff : TablerIcons.pin,
        label: m.pinned ? context.l10n.notesUnpin : context.l10n.notesPin,
        danger: false,
        onTap: () => _cubit.save(id, m.copyWith(pinned: !m.pinned)),
      ),
      (icon: TablerIcons.folderSymlink, label: context.l10n.notesMoveTo, onTap: () => _moveTo(id), danger: false),
      (
        icon: TablerIcons.trash,
        label: context.l10n.notesDelete,
        danger: true,
        onTap: () async {
          final ok = await confirm(
            context,
            title: context.l10n.notesDeleteNoteTitle,
            body: context.l10n.notesDeleteNoteBody,
            action: context.l10n.notesDelete,
          );
          if (ok) await _cubit.delete(id);
        },
      ),
    ];
  }

  Widget _card(NotesState s, MapEntry<String, Memo> e) {
    final m = e.value;
    final inside = m.folder ? s.children(e.key) : const <MapEntry<String, Memo>>[];
    return Flip(
      key: ValueKey(e.key),
      id: e.key,
      positions: _positions.putIfAbsent(_search != null ? '\u0000search' : s.folder, () => {}),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DragCard(
          id: e.key,
          actions: () => _actions(e.key),
          accepts: (d) => _accepts(d, e.key),
          onDrop: (d) => _drop(d, e.key),
          child: m.folder
              ? FolderCard(
                  name: m.title,
                  folders: inside.where((c) => c.value.folder).length,
                  notes: inside.where((c) => !c.value.folder).length,
                  color: m.color == null ? null : tagColor(m.color),
                  starred: m.pinned,
                  onTap: () => _cubit.open(e.key),
                )
              : _NoteCard(memo: m, onTap: () => _open(e.key)),
        ),
      ),
    );
  }

  /// Two note columns on a phone, more as the window grows.
  int _columns(BuildContext context) => switch (WindowSize.of(context)) {
    WindowSize.compact => 2,
    WindowSize.medium => 3,
    WindowSize.expanded => 4,
  };

  @override
  Widget build(BuildContext context) => BlocConsumer<NotesCubit, NotesState>(
    listenWhen: (a, b) => a.messageId != b.messageId,
    listener: (context, s) => s.message == null ? null : toast(context, s.message!),
    builder: (context, s) {
      final path = s.path(s.folder);
      final searching = _search != null;
      // search results get their own spot memory and their own slide-in
      final level = searching ? '\u0000search' : s.folder;
      return PopScope(
        canPop: s.folder == null && !searching,
        onPopInvokedWithResult: (didPop, _) => didPop ? null : (searching ? _endSearch() : _up()),
        child: Scaffold(
          appBar: FadeAppBar(
            leading: searching
                ? IconButton(tooltip: context.l10n.notesCloseSearch, icon: const Icon(TablerIcons.arrowLeft), onPressed: _endSearch)
                : s.folder == null
                ? null
                : IconButton(tooltip: context.l10n.notesBack, icon: const Icon(TablerIcons.arrowLeft), onPressed: _up),
            title: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: searching
                  ? TextField(
                      key: const ValueKey('search'),
                      controller: _search,
                      autofocus: true,
                      onChanged: _cubit.search,
                      textInputAction: TextInputAction.search,
                      decoration: bareField(hintText: context.l10n.notesSearchHint),
                    )
                  : Text(path.lastOrNull?.value.title ?? context.l10n.notesTitle, key: ValueKey(s.folder)),
            ),
            actions: [if (!searching) IconButton(tooltip: context.l10n.notesSearch, icon: const Icon(TablerIcons.search), onPressed: _startSearch)],
          ),
          floatingActionButtonLocation: ExpandableFab.location,
          floatingActionButton: ExpandableFab(
            key: _fab,
            type: ExpandableFabType.up,
            distance: 64,
            childrenAnimation: ExpandableFabAnimation.none,
            overlayStyle: ExpandableFabOverlayStyle(color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.32)),
            openButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, _) => FloatingActionButton(heroTag: null, tooltip: context.l10n.notesAdd, onPressed: onPressed, child: const Icon(TablerIcons.plus)),
            ),
            closeButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, progress) => FloatingActionButton(
                heroTag: null, // the open and close buttons are both on screen: one default tag would clash
                tooltip: context.l10n.notesClose,
                onPressed: onPressed,
                child: RotationTransition(turns: Tween(begin: -0.125, end: 0.0).animate(progress), child: const Icon(TablerIcons.x)),
              ),
            ),
            children: [
              _FabChoice(label: context.l10n.notesNewNote, icon: TablerIcons.pencilPlus, onTap: () => _fabDo(() => _open(null))),
              _FabChoice(label: context.l10n.notesNewFolder, icon: TablerIcons.folderPlus, onTap: () => _fabDo(_newFolder)),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => _cubit.load(force: true),
            child: Readable(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: child),
                ),
                child: FlipArea(
                  key: ValueKey(level),
                  child: Builder(
                    builder: (context) {
                      final columns = _columns(context);
                      final shown = s.shown;
                      // masonry: cards dealt left, right, left… into lazy columns side by side in one scroll, so the
                      // order reads across and a folder of hundreds of notes builds only what is on screen
                      return CustomScrollView(
                        key: ValueKey('grid:$level'),
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AnimatedSize(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    child: path.isEmpty || searching
                                        ? const SizedBox(width: double.infinity)
                                        : _Crumbs(path: path, state: s, onOpen: _cubit.open, onDrop: _cubit.move),
                                  ),
                                  const SizedBox(height: 8),
                                  if (s.status == LoadStatus.failed) ListTile(title: Text(context.l10n.notesLoadFailed)),
                                  if (s.status == LoadStatus.ready && s.memos.isEmpty)
                                    EmptyState(
                                      icon: TablerIcons.notes,
                                      title: context.l10n.notesEmptyTitle,
                                      body: context.l10n.notesEmpty,
                                    ),
                                  if (searching && s.query.trim().isNotEmpty && s.shown.isEmpty)
                                    ListTile(title: Text(context.l10n.notesNoMatch)),
                                  if (!searching && s.status == LoadStatus.ready && s.memos.isNotEmpty && s.shown.isEmpty)
                                    EmptyState(
                                      icon: TablerIcons.folderOpen,
                                      title: context.l10n.notesFolderEmptyTitle,
                                      body: context.l10n.notesFolderEmpty,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                            sliver: SliverCrossAxisGroup(
                              slivers: [
                                for (var col = 0; col < columns; col++) ...[
                                  if (col > 0) const SliverConstrainedCrossAxis(maxExtent: 8, sliver: SliverToBoxAdapter()),
                                  SliverCrossAxisExpanded(
                                    flex: 1,
                                    sliver: SliverList.builder(
                                      itemCount: (shown.length - col + columns - 1) ~/ columns,
                                      itemBuilder: (context, j) => _card(s, shown[j * columns + col]),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The way back up: `Catatan › Kerja › Proyek`. Each step opens that level, and a card dropped on it moves there.
class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.path, required this.state, required this.onOpen, required this.onDrop});
  final List<MapEntry<String, Memo>> path;
  final NotesState state;
  final void Function(String? folder) onOpen;
  final Future<void> Function(List<String> ids, String? into) onDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final steps = <(String?, String)>[
      (null, context.l10n.notesTitle),
      for (final e in path) (e.key, e.value.title.isEmpty ? context.l10n.notesUntitled : e.value.title),
    ];
    // at the left; a long path scrolls, its deepest step in view
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(
        children: [
          for (final (i, (id, name)) in steps.indexed) ...[
            if (i > 0) Icon(TablerIcons.chevronRight, size: 16, color: scheme.onSurfaceVariant),
            DragTarget<String>(
              onWillAcceptWithDetails: (d) => state.canMove(d.data, id),
              onAcceptWithDetails: (d) => onDrop([d.data], id),
              builder: (context, hovering, _) => AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  color: hovering.isNotEmpty ? scheme.primary.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextButton(
                  onPressed: i == steps.length - 1 ? null : () => onOpen(id),
                  child: Text(name),
                ),
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// One choice of the opened add button: its label beside a small button, both tappable.
class _FabChoice extends StatelessWidget {
  const _FabChoice({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: scheme.surfaceContainerHigh,
          elevation: 2,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
        ),
        const SizedBox(width: 12),
        FloatingActionButton.small(heroTag: null, onPressed: onTap, child: Icon(icon)),
      ],
    );
  }
}

/// One note in the grid, in the to-do item's card: heading, then the body up to a few lines, then when it last
/// changed; a pin when pinned.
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
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                    ),
                  ],
                  if (memo.updated > 0) ...[
                    const SizedBox(height: 10),
                    Text(noteWhen(context, memo.updated), style: text.labelSmall?.copyWith(color: scheme.outline)),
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

/// When a note last changed: the time today, else the day.
String noteWhen(BuildContext context, int updated) {
  final t = DateTime.fromMillisecondsSinceEpoch(updated * 1000);
  final now = DateTime.now();
  final locale = Localizations.localeOf(context).toString();
  if (t.year == now.year && t.month == now.month && t.day == now.day) return DateFormat.Hm(locale).format(t);
  return DateFormat.MMMd(locale).format(t);
}
