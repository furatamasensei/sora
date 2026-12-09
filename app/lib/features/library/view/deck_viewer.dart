// One deck of the Library, whole: every page as Sora made it, pinch to zoom, swipe between them, share the page in
// view or open the deck in Google Slides. The chat's deck card opens the same viewer.
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/image_actions.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../l10n/l10n.dart';
import '../../notes/data/notes_repository.dart';

class DeckViewer extends StatefulWidget {
  const DeckViewer({super.key, required this.title, required this.slides, this.url});

  /// The deck's title, as the owner named it.
  final String title;

  /// Each page's picture: an `att:<id>` or the bare attachment id, in page order.
  final List<String> slides;

  /// The file in Google Slides, when there is one to open.
  final String? url;

  @override
  State<DeckViewer> createState() => _DeckViewerState();
}

class _DeckViewerState extends State<DeckViewer> {
  late final NotesRepository _notes = context.read<NotesRepository>();
  late final PageController _pages = PageController();
  int _at = 0;

  static String _src(String slide) => slide.startsWith('att:') ? slide : 'att:$slide';
  static String _id(String slide) => slide.startsWith('att:') ? slide.substring(4) : slide;

  Future<Uint8List?> _bytes(int i) => _notes.image(_src(widget.slides[i]));

  Future<void> _share() async {
    final bytes = await _bytes(_at);
    if (!mounted) return;
    if (bytes == null) {
      toast(context, context.l10n.libraryImageFailed);
      return;
    }
    await sharePicture(bytes, _id(widget.slides[_at]));
  }

  Future<void> _openSlides() async {
    final url = widget.url;
    if (url == null) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final url = widget.url;
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (url != null)
            IconButton(tooltip: l.libraryOpenInSlides, icon: const Icon(TablerIcons.externalLink), onPressed: _openSlides),
          IconButton(tooltip: l.libraryShare, icon: const Icon(TablerIcons.share), onPressed: _share),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: widget.slides.length,
            onPageChanged: (i) => setState(() => _at = i),
            itemBuilder: (context, i) => FutureBuilder<Uint8List?>(
              future: _bytes(i),
              builder: (context, s) {
                final bytes = s.data;
                if (bytes == null) {
                  return Center(
                    child: s.connectionState == ConnectionState.done
                        ? Text(l.libraryImageFailed, style: const TextStyle(color: Colors.white54))
                        : const CircularProgressIndicator(color: Colors.white54),
                  );
                }
                return InteractiveViewer(
                  maxScale: 4,
                  child: Center(child: Image.memory(bytes, fit: BoxFit.contain, cacheWidth: 1440)),
                );
              },
            ),
          ),
          // the page in view, over the slides and out of the way of a swipe
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: IgnorePointer(
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text('${_at + 1} / ${widget.slides.length}', style: const TextStyle(color: Colors.white)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
