import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_expandable_fab/flutter_expandable_fab.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';
import '../data/note_markdown.dart';
import '../../todo/view/widgets/tag_chip.dart' show tagColor;
import 'widgets/folder_card.dart';
import 'widgets/folder_picker.dart';
import 'widgets/note_drag.dart';
import 'widgets/note_image.dart';
import '../data/notes_repository.dart';

/// Free-text notes: pinned first, then newest. The editor shares this page's cubit.
class NotesPage extends StatelessWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(create: (ctx) => NotesCubit(ctx.read<NotesRepository>())..load(), child: const _NotesView());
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
    final id = await _cubit.createFolder('Folder baru', [target, dragged]);
    if (!mounted || !_cubit.state.memos.containsKey(id)) return;
    final name = await askText(context, title: 'Nama folder', action: 'Simpan', initial: 'Folder baru');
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
    final name = await askText(context, title: 'Folder baru', action: 'Buat', initial: 'Folder baru');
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
        (icon: TablerIcons.folderOpen, label: 'Buka', onTap: () => _cubit.open(id), danger: false),
        (
          icon: TablerIcons.pencil,
          label: 'Ganti nama',
          danger: false,
          onTap: () async {
            final name = await askText(context, title: 'Ganti nama', action: 'Simpan', initial: m.title);
            if (name != null && name.trim().isNotEmpty) await _cubit.rename(id, name.trim());
          },
        ),
        (
          icon: m.pinned ? TablerIcons.starOff : TablerIcons.star,
          label: m.pinned ? 'Lepas bintang' : 'Bintangi',
          danger: false,
          onTap: () => _cubit.star(id, !m.pinned),
        ),
        (
          icon: TablerIcons.palette,
          label: 'Warna…',
          danger: false,
          onTap: () async {
            final c = await pickColor(context, m.color);
            if (c != null) await _cubit.setColor(id, c.$1);
          },
        ),
        (icon: TablerIcons.folderSymlink, label: 'Pindahkan ke…', onTap: () => _moveTo(id), danger: false),
        (
          icon: TablerIcons.trash,
          label: 'Hapus',
        danger: true,
          onTap: () async {
            if (await confirm(context, title: 'Hapus folder ini?', body: 'Isinya pindah ke folder di atasnya.')) await _cubit.deleteFolder(id);
          },
        ),
      ];
    }
    return [
      (icon: TablerIcons.fileText, label: 'Buka', onTap: () => _open(id), danger: false),
      (
        icon: m.pinned ? TablerIcons.pinnedOff : TablerIcons.pin,
        label: m.pinned ? 'Lepas sematan' : 'Sematkan',
        danger: false,
        onTap: () => _cubit.save(id, m.copyWith(pinned: !m.pinned)),
      ),
      (icon: TablerIcons.folderSymlink, label: 'Pindahkan ke…', onTap: () => _moveTo(id), danger: false),
      (
        icon: TablerIcons.trash,
        label: 'Hapus',
        danger: true,
        onTap: () async {
          if (await confirm(context, title: 'Hapus catatan ini?', body: 'Terhapus di semua perangkat.')) await _cubit.delete(id);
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
          appBar: AppBar(
            leading: searching
                ? IconButton(tooltip: 'Tutup pencarian', icon: const Icon(TablerIcons.arrowLeft), onPressed: _endSearch)
                : s.folder == null
                ? null
                : IconButton(tooltip: 'Kembali', icon: const Icon(TablerIcons.arrowLeft), onPressed: _up),
            title: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: searching
                  ? TextField(
                      key: const ValueKey('search'),
                      controller: _search,
                      autofocus: true,
                      onChanged: _cubit.search,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(hintText: 'Cari di catatan', border: InputBorder.none),
                    )
                  : Text(path.lastOrNull?.value.title ?? 'Catatan', key: ValueKey(s.folder)),
            ),
            actions: [if (!searching) IconButton(tooltip: 'Cari', icon: const Icon(TablerIcons.search), onPressed: _startSearch)],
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
              builder: (context, onPressed, _) => FloatingActionButton(heroTag: null, tooltip: 'Tambah', onPressed: onPressed, child: const Icon(TablerIcons.plus)),
            ),
            closeButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, progress) => FloatingActionButton(
                heroTag: null, // the open and close buttons are both on screen: one default tag would clash
                tooltip: 'Tutup',
                onPressed: onPressed,
                child: RotationTransition(turns: Tween(begin: -0.125, end: 0.0).animate(progress), child: const Icon(TablerIcons.x)),
              ),
            ),
            children: [
              _FabChoice(label: 'Catatan baru', icon: TablerIcons.pencilPlus, onTap: () => _fabDo(() => _open(null))),
              _FabChoice(label: 'Folder baru', icon: TablerIcons.folderPlus, onTap: () => _fabDo(_newFolder)),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _cubit.load,
            child: Readable(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: path.isEmpty || searching ? const SizedBox(width: double.infinity) : _Crumbs(path: path, state: s, onOpen: _cubit.open, onDrop: _cubit.move),
                  ),
                  const SizedBox(height: 8),
                  if (s.status == LoadStatus.failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
                  if (s.status == LoadStatus.ready && s.memos.isEmpty)
                    const ListTile(title: Text('Belum ada catatan. Tulis di sini, atau minta Sora: "catat ide ini…".')),
                  if (searching && s.query.trim().isNotEmpty && s.shown.isEmpty) const ListTile(title: Text('Tidak ada yang cocok.')),
                  if (!searching && s.status == LoadStatus.ready && s.memos.isNotEmpty && s.shown.isEmpty)
                    const ListTile(title: Text('Folder ini kosong. Seret catatan ke sini, atau tulis yang baru.')),
                  // opening a folder slides its level in
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    // masonry: two columns, cards dealt left, right, left… so the order reads across
                    child: FlipArea(
                      key: ValueKey(level),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final col in [0, 1]) ...[
                            if (col == 1) const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                children: [
                                  for (final (i, e) in s.shown.indexed)
                                    if (i % 2 == col) _card(s, e),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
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
    final steps = <(String?, String)>[(null, 'Catatan'), for (final e in path) (e.key, e.value.title.isEmpty ? 'Tanpa nama' : e.value.title)];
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
