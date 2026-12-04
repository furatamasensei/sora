import 'dart:typed_data';

import 'note_images.dart';

/// A browser tab has no folder to come back to: an image lives only while the page is open, and is uploaded at once
/// anyway.
NoteImages createNoteImages() => _MemoryNoteImages();

class _MemoryNoteImages implements NoteImages {
  final _kept = <String, Uint8List>{};

  @override
  Future<void> keep(String key, String ext, Uint8List bytes) async => _kept['$key.$ext'] = bytes;

  @override
  Future<List<WaitingImage>> waiting() async => [for (final e in _kept.entries) (name: e.key, bytes: e.value)];

  @override
  Future<void> remove(String name) async => _kept.remove(name);
}