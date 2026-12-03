import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'note_images.dart';

NoteImages createNoteImages() => _DiskNoteImages();

class _DiskNoteImages implements NoteImages {
  Future<Directory> _dir() async => Directory('${(await getApplicationSupportDirectory()).path}/note_images');

  @override
  Future<void> keep(String key, String ext, Uint8List bytes) async {
    final f = File('${(await _dir()).path}/$key.$ext');
    await f.create(recursive: true);
    await f.writeAsBytes(bytes);
  }

  @override
  Future<List<WaitingImage>> waiting() async {
    try {
      final dir = await _dir();
      if (!await dir.exists()) return const [];
      return [
        await for (final f in dir.list())
          if (f is File) (name: f.uri.pathSegments.last, bytes: await f.readAsBytes()),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> remove(String name) async {
    try {
      await File('${(await _dir()).path}/$name').delete();
    } catch (_) {}
  }
}