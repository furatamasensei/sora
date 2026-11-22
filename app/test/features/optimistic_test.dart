import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yui_companion/features/todo/data/todo_filter.dart';
import 'package:yui_companion/core/load_status.dart';
import 'package:yui_companion/features/notes/bloc/notes_cubit.dart';
import 'package:yui_companion/features/notes/data/notes_repository.dart';
import 'package:yui_companion/features/todo/bloc/todo_lists_cubit.dart';
import 'package:yui_companion/features/todo/data/todo_repository.dart';

import '../support/fake_server.dart';

/// `/notes`, `/settings` and `/memos` as the server has them; `down` = no network.
class Srv {
  bool down = false;
  (int, Object?) handle(String m, String p, Object? b) {
    if (down) throw 'offline';
    return switch (p) {
      '/notes' => (200, {'a': ['susu'], 'b': ['telur']}),
      '/settings' => (200, {'todo_order': ['b', 'a'], 'todo_tags': {'kerja': '#64B5F6'}, 'todo_meta': {'b': {'tags': ['kerja']}}}),
      '/memos' => (200, {'m1': {'title': 'Rapat', 'body': 'x', 'updated': 1}}),
      _ => (404, null),
    };
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('after the prefetch a to-do page starts ready, ordered, with chips and colours: no loading frame', () async {
    final repo = TodoRepository(apiOn(ScriptedServer(Srv().handle)));
    await repo.prefetch();
    final s = TodoListsCubit(repo).state; // before load() — the very first frame
    expect(s.status, LoadStatus.ready);
    expect(s.visible.map((e) => e.key), ['b', 'a']);
    expect(s.meta['b']?.tags, ['kerja']);
    expect(s.tags['kerja'], '#64B5F6');
  });

  test('saved order, tags and meta are what the next visit starts with', () async {
    final repo = TodoRepository(apiOn(ScriptedServer(Srv().handle)));
    await repo.prefetch();
    await repo.saveOrder(['a', 'b']);
    expect(TodoListsCubit(repo).state.order, ['a', 'b']);
  });

  test('after the prefetch the notes page starts ready: no loading frame', () async {
    final repo = NotesRepository(apiOn(ScriptedServer(Srv().handle)));
    await repo.prefetch();
    final s = NotesCubit(repo).state;
    expect(s.status, LoadStatus.ready);
    expect(s.memos.keys, ['m1']);
  });

  test('offline at start: the prefetch fills memory from the disk cache', () async {
    final srv = Srv();
    final api = apiOn(ScriptedServer(srv.handle));
    await TodoRepository(api).prefetch(); // an earlier run cached the replies
    srv.down = true;
    final repo = TodoRepository(api); // a fresh start, same disk cache
    await repo.prefetch();
    final s = TodoListsCubit(repo).state;
    expect(s.status, LoadStatus.ready);
    expect(s.visible.map((e) => e.key), ['b', 'a']);
  });

  test('the chosen filter is kept on the device: the next visit and the next app start begin with it', () async {
    final api = apiOn(ScriptedServer(Srv().handle));
    final repo = TodoRepository(api);
    await repo.prefetch();
    final c = TodoListsCubit(repo);
    c.setFilter(const TodoFilter(tags: {'kerja'}, due: Due.week, by: By.sora));
    await Future<void>.delayed(Duration.zero);
    expect(TodoListsCubit(repo).state.filter, const TodoFilter(tags: {'kerja'}, due: Due.week, by: By.sora), reason: 'next visit');
    final restarted = TodoRepository(api);
    await restarted.prefetch();
    expect(TodoListsCubit(restarted).state.filter, const TodoFilter(tags: {'kerja'}, due: Due.week, by: By.sora), reason: 'next start');
  });
}
