import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yui_companion/features/notes/data/memo.dart';
import 'package:yui_companion/features/notes/data/notes_repository.dart';

import '../../support/fake_server.dart';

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
      pendingDir: () async => dir,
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
      pendingDir: () async => dir,
      retryAfter: (_) => Duration.zero,
    );
    expect(await repo.image('local:p7'), bytes, reason: 'shown from its file meanwhile');
    final done = repo.uploaded.first;
    await repo.prefetch();
    expect(await done, ('local:p7', 'att:a7'));
  });
}
