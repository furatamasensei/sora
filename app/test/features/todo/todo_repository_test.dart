import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

import '../../support/fake_server.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('update captures server-returned gcal_id and gcal_hash in return value and memory', () async {
    var notes = <String, Object?>{
      'kerja': [
        {'text': 'Kirim laporan', 'due': '2026-12-02T10:00', 'done': false},
      ],
    };

    final api = apiOn(
      ScriptedServer((method, path, body) {
        if (path != '/notes') return (404, null);
        if (method == 'PUT' && body is Map) {
          final incoming = (body['kerja'] as List).cast<Map>().single;
          notes = {
            'kerja': [
              {...incoming, 'gcal_id': 'gc_todo_1', 'gcal_hash': 'hash_todo_1'},
            ],
          };
        }
        return (200, notes);
      }),
    );

    final repo = TodoRepository(api);
    final saved = await repo.update('kerja', (items) => [items.single.copyWith(done: true)]);

    expect(saved, isNotNull);
    expect(saved!.single.done, isTrue);
    expect(saved.single.gcalId, 'gc_todo_1');
    expect(saved.single.gcalHash, 'hash_todo_1');

    final memItem = repo.snapshot?.lists['kerja']?.single;
    expect(memItem?.done, isTrue);
    expect(memItem?.gcalId, 'gc_todo_1');
    expect(memItem?.gcalHash, 'hash_todo_1');
  });

  test('update falls back to local next list when PUT /notes response is null or empty', () async {
    var returnNull = true;
    final api = apiOn(
      ScriptedServer((method, path, body) {
        if (path != '/notes') return (404, null);
        if (method == 'PUT') return (200, returnNull ? null : <String, Object?>{});
        return (200, {
          'kerja': [
            {'text': 'Bayar pajak', 'done': false},
          ],
        });
      }),
    );

    final repo = TodoRepository(api);
    final savedNull = await repo.update('kerja', (items) => [items.single.copyWith(done: true)]);
    expect(savedNull?.single.done, isTrue);
    expect(repo.snapshot?.lists['kerja']?.single.done, isTrue);

    returnNull = false;
    final savedEmpty = await repo.update('kerja', (items) => [items.single.copyWith(done: true)]);
    expect(savedEmpty?.single.done, isTrue);
    expect(repo.snapshot?.lists['kerja']?.single.done, isTrue);
  });

  test('followSora refreshes todo memory on changed(todo) and ignores other events', () async {
    var gets = 0;
    Completer<void>? fetched;
    final api = apiOn(
      ScriptedServer((method, path, body) {
        if (method == 'GET' && path == '/notes') {
          gets++;
          fetched?.complete();
          fetched = null;
          return (200, {
            'kerja': [
              {'text': 'Dari Sora', 'due': '2026-12-03', 'gcal_id': 'gc_sora'},
            ],
          });
        }
        return (404, null);
      }),
    );

    final repo = TodoRepository(api);
    final ctrl = StreamController<({String kind, String text})>.broadcast();
    final sub = repo.followSora(ctrl.stream);

    ctrl.add((kind: 'changed', text: 'finance'));
    ctrl.add((kind: 'tool_call', text: 'todo'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(gets, 0);
    expect(repo.snapshot, isNull);

    fetched = Completer<void>();
    ctrl.add((kind: 'changed', text: 'todo'));
    await fetched!.future;
    for (var i = 0; i < 50 && repo.snapshot == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(gets, 1);
    expect(repo.snapshot?.lists['kerja']?.single.text, 'Dari Sora');
    expect(repo.snapshot?.lists['kerja']?.single.gcalId, 'gc_sora');

    await sub.cancel();
    await ctrl.close();
  });
}
