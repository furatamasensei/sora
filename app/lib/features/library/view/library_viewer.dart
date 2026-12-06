// One picture of the Library, whole: pinch to zoom, swipe to the next, save it to the phone's gallery or share it.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../l10n/l10n.dart';
import '../../notes/data/notes_repository.dart';
import '../data/library_repository.dart';

class LibraryViewer extends StatefulWidget {
  const LibraryViewer({super.key, required this.images, required this.index});

  /// The grid's pictures, so a swipe moves through them without another request.
  final List<LibraryImage> images;
  final int index;

  @override
  State<LibraryViewer> createState() => _LibraryViewerState();
}

class _LibraryViewerState extends State<LibraryViewer> {
  late final NotesRepository _notes = context.read<NotesRepository>();
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _at = widget.index;

  LibraryImage get _image => widget.images[_at];

  Future<Uint8List?> _bytes() => _notes.image(_image.src);

  Future<void> _download() async {
    final l = context.l10n;
    final bytes = await _bytes();
    if (!mounted) return;
    if (bytes == null) {
      toast(context, l.libraryImageFailed);
      return;
    }
    try {
      // putImageBytes asks for the permission itself; this is only the "no" case, said plainly
      if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
        if (mounted) toast(context, l.librarySaveFailed);
        return;
      }
      await Gal.putImageBytes(bytes, name: 'sora-${_image.id}');
      if (mounted) toast(context, l.librarySaved);
    } catch (_) {
      if (mounted) toast(context, l.librarySaveFailed);
    }
  }

  Future<void> _share() async {
    final l = context.l10n;
    final bytes = await _bytes();
    if (!mounted) return;
    if (bytes == null) {
      toast(context, l.libraryImageFailed);
      return;
    }
    final file = File('${(await getTemporaryDirectory()).path}/sora-${_image.id}.jpg');
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/jpeg')]));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        title: Text('${_at + 1} / ${widget.images.length}'),
        actions: [
          IconButton(tooltip: l.libraryDownload, icon: const Icon(TablerIcons.download), onPressed: _download),
          IconButton(tooltip: l.libraryShare, icon: const Icon(TablerIcons.share), onPressed: _share),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _at = i),
        itemBuilder: (context, i) => FutureBuilder<Uint8List?>(
          future: _notes.image(widget.images[i].src),
          builder: (context, s) {
            final bytes = s.data;
            if (bytes == null) {
              return Center(
                child: s.connectionState == ConnectionState.done
                    ? const Icon(TablerIcons.photoOff, color: Colors.white54, size: 48)
                    : const CircularProgressIndicator(color: Colors.white54),
              );
            }
            return InteractiveViewer(
              maxScale: 4,
              child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
            );
          },
        ),
      ),
    );
  }
}
