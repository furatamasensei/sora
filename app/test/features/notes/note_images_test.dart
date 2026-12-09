import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/features/notes/data/memo.dart';
import 'package:sora/features/notes/data/note_images.dart';
import 'package:sora/features/notes/data/notes_repository.dart';

import '../../support/fake_server.dart';

/// The phone's own store, in a temp folder the test can look into.
class TestImages implements NoteImages {
  TestImages(this.dir);
  final Directory dir;

  @override
  Future<void> keep(String key, String ext, Uint8List bytes) => File('${dir.path}/$key.$ext').writeAsBytes(bytes);

  @override
  Future<List<WaitingImage>> waiting() async => [
    await for (final f in dir.list()) if (f is File) (name: f.uri.pathSegments.last, bytes: await f.readAsBytes()),
  ];

  @override
  Future<void> remove(String name) async {
    final f = File('${dir.path}/$name');
    if (await f.exists()) await f.delete();
  }
}

void main() {
  late Directory dir;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('note_images');
  });
  tearDown(() => dir.delete(recursive: true));

  // the fake server reads bodies as JSON
  final bytes = Uint8List.fromList(utf8.encode('[1]'));

  test('a picked image shows at once, uploads until stored, and saved notes get its stored src', () async {
    var tries = 0;
    final memos = <String, Object?>{};
    final repo = NotesRepository(
      apiOn(ScriptedServer((m, p, b) {
        if (p == '/attachments') return ++tries < 3 ? throw 'offline' : (200, {'id': 'a1'});
        if (m == 'PUT' && p == '/memos') memos.addAll(b! as Map<String, Object?>);
        return (200, memos);
      })),
      images: TestImages(dir),
      retryAfter: (_) => Duration.zero,
    );
    final src = repo.addImage('foto.png', bytes);
    expect(src, startsWith('local:'));
    expect(await repo.image(src), bytes, reason: 'shown before the upload ends');
    await repo.save('n1', Memo(body: 'x\n![]($src)'));
    expect(await repo.uploaded.first, (src, 'att:a1'));
    expect(tries, 3, reason: 'a failed upload is tried again, never dropped');
    expect(identical(await repo.image('att:a1'), await repo.image(src)), isTrue,
        reason: 'the same bytes object, so the shown image is not decoded again (it blinked)');
    expect((memos['n1']! as Map)['body'], 'x\n![](att:a1)', reason: 'the saved note gets the stored image');
    await repo.save('n1', Memo(body: 'x\n![]($src)'));
    expect((memos['n1']! as Map)['body'], 'x\n![](att:a1)', reason: 'a later save with the placeholder too');
    expect(dir.listSync(), isEmpty, reason: 'its waiting file is gone');
  });

  test('an upload left from an earlier run goes on at the next start', () async {
    await File('${dir.path}/p7.jpg').writeAsBytes(bytes);
    final repo = NotesRepository(
      apiOn(ScriptedServer((m, p, b) => p == '/attachments' ? (200, {'id': 'a7'}) : (200, <String, Object?>{}))),
      images: TestImages(dir),
      retryAfter: (_) => Duration.zero,
    );
    expect(await repo.image('local:p7'), bytes, reason: 'shown from its file meanwhile');
    final done = repo.uploaded.first;
    await repo.prefetch();
    expect(await done, ('local:p7', 'att:a7'));
  });

  test('images taken out of a note, or with the note, are deleted from the server', () async {
    final deleted = <String>[];
    final repo = NotesRepository(
      apiOn(ScriptedServer((m, p, b) {
        if (m == 'DELETE') deleted.add(p);
        return (200, <String, Object?>{});
      })),
      images: TestImages(dir),
      retryAfter: (_) => Duration.zero,
    );
    await repo.save('n1', const Memo(body: 'a\n![](att:x1)\n![](att:x2)'));
    await repo.save('n1', const Memo(body: 'a\n![](att:x2)'));
    await Future<void>.delayed(const Duration(milliseconds: 10)); // deleted in the background
    expect(deleted, ['/attachments/x1']);
    await repo.save('n1', null);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(deleted, ['/attachments/x1', '/attachments/x2']);
  });

  test('an image put in and taken out before the note was saved is not kept either', () async {
    final deleted = <String>[];
    var uploads = 0;
    final repo = NotesRepository(
      apiOn(ScriptedServer((m, p, b) {
        if (m == 'DELETE') deleted.add(p);
        if (p == '/attachments') return (200, {'id': 'u${++uploads}'});
        return (200, <String, Object?>{});
      })),
      images: TestImages(dir),
      retryAfter: (_) => Duration.zero,
    );
    // stored already, then dropped
    final a = repo.addImage('a.png', bytes);
    await repo.uploaded.first;
    repo.discard(a);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(deleted, ['/attachments/u1']);
    // dropped while it uploads: deleted as soon as it lands
    final b = repo.addImage('b.png', bytes);
    repo.discard(b);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(deleted.length + (uploads == 1 ? 1 : 0), 2, reason: 'never uploaded, or deleted once stored');
    expect(dir.listSync(), isEmpty);
  });

  test('image cache caps att: entries at 20 LRU without evicting local: entries', () async {
    final dir = await Directory.systemTemp.createTemp('note_img_lru_');
    addTearDown(() => dir.delete(recursive: true));
    final fetched = <String>[];
    final repo = NotesRepository(
      apiOn(ScriptedServer((m, p, b) {
        if (m == 'GET' && p.startsWith('/attachments/')) {
          fetched.add(p);
          return (200, Uint8List.fromList([1, 2, 3]));
        }
        return (200, <String, Object?>{});
      })),
      images: TestImages(dir),
    );
    repo.remember('local:pending1', Uint8List.fromList([9]));
    for (var i = 0; i < 21; i++) {
      repo.remember('att:a$i', Uint8List.fromList([i]));
    }
    expect(await repo.image('local:pending1'), [9]);
    await repo.image('att:a0');
    expect(fetched, contains('/attachments/a0'));
  });
}