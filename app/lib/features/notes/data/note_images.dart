// A note's image on its way to the server. Kept on disk so an app restart resumes the upload; a browser tab keeps it
// in memory (the platform's own file lives beside this one).
import 'dart:typed_data';

export 'note_images_io.dart' if (dart.library.js_interop) 'note_images_web.dart' show createNoteImages;

/// `key.ext` of an image still waiting to be stored, with its bytes.
typedef WaitingImage = ({String name, Uint8List bytes});

abstract interface class NoteImages {
  /// Keeps [bytes] as `key.ext` until it is stored.
  Future<void> keep(String key, String ext, Uint8List bytes);

  /// Every kept image, for the resume after a restart.
  Future<List<WaitingImage>> waiting();

  /// Forgets `name` once it is stored (or given up on).
  Future<void> remove(String name);
}
