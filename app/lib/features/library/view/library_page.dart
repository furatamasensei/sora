// The Library, in three tabs: the pictures Sora drew (Gambar, first), the decks it composed (Presentasi), each a
// two-column grid, and the Google files it made (Dokumen, a list); newest first and paged as they scroll. A tap opens
// the picture whole, the deck's viewer, or the file in the app's viewer.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/paging.dart';
import '../../../core/watch_changes.dart';
import '../../../core/widgets/edge_fade.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../l10n/l10n.dart';
import '../../integrations/view/widgets/tool_tile.dart';
import '../../notes/data/notes_repository.dart';
import '../../viewer/viewer_cubit.dart';
import '../../viewer/viewer_panel.dart';
import '../data/library_repository.dart';
import 'deck_viewer.dart';
import 'library_viewer.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final LibraryRepository _repo = context.read<LibraryRepository>();
  late final NotesRepository _notes = context.read<NotesRepository>();
  late final Paged<LibraryImage> _paged = Paged<LibraryImage>(
    (cursor) => _repo.page(cursor: cursor),
    keyOf: (image) => image.id,
  )..seed(_repo.snapshot ?? const []);
  late final Paged<LibraryDeck> _decks = Paged<LibraryDeck>(
    (cursor) => _repo.decks(cursor: cursor),
    keyOf: (deck) => deck.id,
  )..seed(_repo.deckSnapshot ?? const []);
  late final Paged<LibraryDocument> _documents = Paged<LibraryDocument>(
    (cursor) => _repo.documents(cursor: cursor),
    keyOf: (doc) => doc.id,
  )..seed(_repo.documentSnapshot ?? const []);
  StreamSubscription<void>? _imageSub;
  StreamSubscription<void>? _deckSub;
  StreamSubscription<void>? _documentSub;

  @override
  void initState() {
    super.initState();
    _paged.more();
    _decks.more();
    _documents.more();
    _imageSub = watchChanges(() => _repo.imageChanges, () {
      if (!mounted) return;
      final page = _repo.firstPage;
      if (page != null) _paged.replace(page);
    });
    _deckSub = watchChanges(() => _repo.deckChanges, () {
      if (!mounted) return;
      final page = _repo.firstDeckPage;
      if (page != null) _decks.replace(page);
    });
    _documentSub = watchChanges(() => _repo.documentChanges, () {
      if (!mounted) return;
      final page = _repo.firstDocumentPage;
      if (page != null) _documents.replace(page);
    });
  }

  @override
  void dispose() {
    _imageSub?.cancel();
    _deckSub?.cancel();
    _documentSub?.cancel();
    _paged.dispose();
    _decks.dispose();
    _documents.dispose();
    super.dispose();
  }

  void _open(List<LibraryImage> images, int index) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => LibraryViewer(images: images, index: index)),
  );

  void _openDeck(LibraryDeck deck) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DeckViewer(
        title: deck.title,
        slides: deck.slides,
        url: deck.url.isEmpty ? null : deck.url,
      ),
    ),
  );

  void _openDocument(LibraryDocument doc) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ViewerPage(
        file: ViewerFile(tool: doc.tool, id: doc.id, name: doc.name, url: doc.url),
      ),
    ),
  );

  /// A page that could not be read: one retry line, as every list has.
  Widget _retry(VoidCallback retry) => Center(
    child: TextButton.icon(
      onPressed: retry,
      icon: const Icon(TablerIcons.refresh, size: 18),
      label: Text(context.l10n.listRetry),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: FadeAppBar(
          title: Text(l.shellPageLibrary),
          bottom: TabBar(
            tabs: [
              Tab(text: l.libraryTabPictures),
              Tab(text: l.libraryTabPresentasi),
              Tab(text: l.libraryTabDocuments),
            ],
          ),
        ),
        body: TabBarView(children: [_picturesTab(), _decksTab(), _documentsTab()]),
      ),
    );
  }

  Widget _documentsTab() => ListenableBuilder(
    listenable: _documents,
    builder: (context, _) {
      final docs = _documents.items;
      if (docs.isEmpty) {
        // like every page: what was prefetched shows at once; a first load shows nothing, no spinner
        if (_documents.loading) return const SizedBox.shrink();
        if (_documents.failed) return _retry(_documents.retry);
        return EmptyState(
          icon: TablerIcons.fileText,
          title: context.l10n.libraryDocumentsEmptyTitle,
          body: context.l10n.libraryDocumentsEmptyBody,
        );
      }
      final day = DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag());
      return RefreshIndicator(
        onRefresh: () => _documents.refresh(loader: () => _repo.documents(force: true)),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < pagedReach) _documents.more();
            return false;
          },
          child: ListView.builder(
            key: const PageStorageKey('library-documents'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final doc = docs[i];
              return ListTile(
                key: ValueKey('document-${doc.id}'),
                leading: ToolIcon(id: doc.tool, size: 40),
                title: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(day.format(DateTime.fromMillisecondsSinceEpoch(doc.created * 1000))),
                onTap: () => _openDocument(doc),
              );
            },
          ),
        ),
      );
    },
  );

  Widget _decksTab() => ListenableBuilder(
    listenable: _decks,
    builder: (context, _) {
      final decks = _decks.items;
      if (decks.isEmpty) {
        // like every page: what was prefetched shows at once; a first load shows nothing, no spinner
        if (_decks.loading) return const SizedBox.shrink();
        if (_decks.failed) return _retry(_decks.retry);
        return EmptyState(
          icon: TablerIcons.presentation,
          title: context.l10n.libraryDecksEmptyTitle,
          body: context.l10n.libraryDecksEmptyBody,
        );
      }
      return RefreshIndicator(
        onRefresh: () => _decks.refresh(loader: () => _repo.decks(force: true)),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < pagedReach) _decks.more();
            return false;
          },
          child: GridView.builder(
            key: const PageStorageKey('library-decks'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 16 / 9,
            ),
            itemCount: decks.length,
            itemBuilder: (context, i) => _DeckTile(
              deck: decks[i],
              notes: _notes,
              onTap: () => _openDeck(decks[i]),
            ),
          ),
        ),
      );
    },
  );

  Widget _picturesTab() => ListenableBuilder(
    listenable: _paged,
    builder: (context, _) {
      final images = _paged.items;
      if (images.isEmpty) {
        // like every page: what was prefetched shows at once; a first load shows nothing, no spinner
        if (_paged.loading) return const SizedBox.shrink();
        if (_paged.failed) return _retry(_paged.retry);
        return EmptyState(icon: TablerIcons.photo, title: context.l10n.libraryEmptyTitle, body: context.l10n.libraryEmptyBody);
      }
      return RefreshIndicator(
        onRefresh: () => _paged.refresh(loader: () => _repo.page(force: true)),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < pagedReach) _paged.more();
            return false;
          },
          child: GridView.builder(
            key: const PageStorageKey('library-pictures'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: images.length,
            itemBuilder: (context, i) => _Tile(
              image: images[i],
              notes: _notes,
              onTap: () => _open(images, i),
            ),
          ),
        ),
      );
    },
  );
}

/// One deck: its first page as the cover (16:9, cropped to fill its cell), no caption. A tap opens the slides.
class _DeckTile extends StatelessWidget {
  const _DeckTile({required this.deck, required this.notes, required this.onTap});
  final LibraryDeck deck;
  final NotesRepository notes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return GestureDetector(
      key: ValueKey('deck-${deck.id}'),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: FutureBuilder<Uint8List?>(
          future: notes.image(deck.cover),
          builder: (context, s) {
            final bytes = s.data;
            if (bytes == null) {
              return ColoredBox(
                color: c.surfaceContainerHighest,
                child: s.connectionState == ConnectionState.done
                    ? Icon(TablerIcons.photoOff, color: c.onSurfaceVariant)
                    : null,
              );
            }
            return Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 700);
          },
        ),
      ),
    );
  }
}

/// One picture: its bytes come through the account API, cached once per run, cropped to fill its cell.
class _Tile extends StatelessWidget {
  const _Tile({required this.image, required this.notes, required this.onTap});
  final LibraryImage image;
  final NotesRepository notes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return GestureDetector(
      key: ValueKey('picture-${image.id}'),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: FutureBuilder<Uint8List?>(
          future: notes.image(image.src),
          builder: (context, s) {
            final bytes = s.data;
            if (bytes == null) {
              return ColoredBox(
                color: c.surfaceContainerHighest,
                child: s.connectionState == ConnectionState.done
                    ? Icon(TablerIcons.photoOff, color: c.onSurfaceVariant)
                    : null,
              );
            }
            return Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 700);
          },
        ),
      ),
    );
  }
}
