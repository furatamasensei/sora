// The Library: the pictures Sora drew for the account, a two-column grid, newest first. A tap opens one whole;
// older pictures load as the grid is scrolled. No captions: the picture is the content.
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/paging.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../l10n/l10n.dart';
import '../../notes/data/notes_repository.dart';
import '../data/library_repository.dart';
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

  void _open(List<LibraryImage> images, int index) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => LibraryViewer(images: images, index: index)),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.shellPageLibrary)),
      body: ListenableBuilder(
        listenable: _paged,
        builder: (context, _) {
          final images = _paged.items;
          if (images.isEmpty) {
            // like every page: what was prefetched shows at once; a first load shows nothing, no spinner
            if (_paged.loading) return const SizedBox.shrink();
            if (_paged.failed) {
              return Center(
                child: TextButton.icon(
                  onPressed: _paged.retry,
                  icon: const Icon(TablerIcons.refresh, size: 18),
                  label: Text(l.listRetry),
                ),
              );
            }
            return EmptyState(icon: TablerIcons.photo, title: l.libraryEmptyTitle, body: l.libraryEmptyBody);
          }
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < pagedReach) _paged.more();
              return false;
            },
            child: GridView.builder(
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
          );
        },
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
