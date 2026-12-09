import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../data/notes_repository.dart';

/// A note's image by its src (`att:<id>`, or `local:<key>` while it uploads), fetched once per app run: a spinner while it loads, a broken-photo icon
/// when it cannot. `height` crops it (a card's thumbnail); without, it shows whole at the full width.
class NoteImage extends StatelessWidget {
  const NoteImage(this.src, {super.key, this.height});
  final String src;
  final double? height;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: context.read<NotesRepository>().image(src),
    builder: (context, s) {
      final bytes = s.data;
      final broken = SizedBox(height: height ?? 160, child: Center(child: Icon(TablerIcons.photoOff, color: Theme.of(context).colorScheme.onSurfaceVariant)));
      if (bytes != null) {
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
        return Image.memory(
          bytes,
          height: height,
          width: double.infinity,
          fit: height == null ? BoxFit.fitWidth : BoxFit.cover,
          cacheHeight: height != null ? (height! * dpr).round().clamp(120, 1080) : null,
          cacheWidth: height == null ? ((MediaQuery.maybeSizeOf(context)?.width ?? 480) * dpr).round().clamp(480, 1440) : null,
          errorBuilder: (_, _, _) => broken,
        );
      }
      if (s.connectionState == ConnectionState.done) return broken;
      return SizedBox(
        height: height ?? 160,
        child: const Center(child: CircularProgressIndicator()),
      );
    },
  );
}

/// Shows a note's images in the editor, rounded, on lines of their own.
class NoteImageEmbed extends EmbedBuilder {
  const NoteImageEmbed();

  @override
  String get key => BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: NoteImage(embedContext.node.value.data as String)),
    );
  }
}
