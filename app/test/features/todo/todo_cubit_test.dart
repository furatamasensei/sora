import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yui_companion/core/load_status.dart';
import 'package:yui_companion/features/calendar/data/calendar_repository.dart';
import 'package:yui_companion/features/todo/bloc/todo_list_cubit.dart';
import 'package:yui_companion/features/todo/bloc/todo_lists_cubit.dart';
import 'package:yui_companion/features/todo/data/todo_filter.dart';
import 'package:yui_companion/features/todo/data/todo_item.dart';
import 'package:yui_companion/features/todo/data/todo_repository.dart';

class MockRepo extends Mock implements TodoRepository {}

class MockCalendar extends Mock implements CalendarRepository {}

/// A repository whose server copy lives in `server`; `failSaves` makes every save fail.
MockRepo fakeRepo(TodoLists server, {bool failSaves = false, TodoLists? cache}) {
  final r = MockRepo();
  when(r.cached).thenAnswer((_) async => cache);
  when(r.order).thenAnswer((_) async => const []);
  registerFallbackValue(const TodoFilter()); // for files that use this helper without their own setUpAll
  when(() => r.filter).thenReturn(const TodoFilter());
  when(() => r.saveFilter(any())).thenAnswer((_) async {});
  when(r.cachedOrder).thenAnswer((_) async => const []);
  when(r.cachedTags).thenAnswer((_) async => const <String, String>{});
  when(r.cachedMeta).thenAnswer((_) async => const <String, TodoMeta>{});
  when(r.tags).thenAnswer((_) async => const <String, String>{});
  when(r.meta).thenAnswer((_) async => const <String, TodoMeta>{});
  when(() => r.saveMeta(any())).thenAnswer((_) async => true);
  when(() => r.saveTags(any())).thenAnswer((_) async => true);
  when(() => r.deleteTag(any())).thenAnswer((_) async => true);
  when(r.fetch).thenAnswer((_) async => (lists: {for (final e in server.entries) e.key: [...e.value]}, stale: false));
  when(() => r.update(any(), any())).thenAnswer((inv) async {
    if (failSaves) return null;
    final name = inv.positionalArguments[0] as String;
    final change = inv.positionalArguments[1] as List<TodoItem> Function(List<TodoItem>);
    return server[name] = change([...?server[name]]);
  });
  return r;
}

void main() {
  test('the main to-do is not a list card, its tasks still count in each tab', () {
    const open = TodoItem('Ngajar'), done = TodoItem('Beli galon', done: true);
    const s = TodoListsState(lists: {inboxList: [open, done], 'belanja': [TodoItem('susu')]}, status: LoadStatus.ready);
    expect(s.visible.map((e) => e.key), ['belanja']);
    expect(s.inbox, [open, done]);
    expect((s.hasAny(done: false), s.hasAny(done: true)), (true, true), reason: 'a done main task fills the done tab');
  });

  setUpAll(() {
    registerFallbackValue(<String, String>{});
    registerFallbackValue(<String, TodoMeta>{});
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(const TodoFilter());
  });
  const susu = TodoItem('susu'), telur = TodoItem('telur');

  group('TodoListsCubit', () {
    blocTest<TodoListsCubit, TodoListsState>(
      'shows the cached copy at once, then the server copy',
      build: () => TodoListsCubit(fakeRepo({'belanja': [susu, telur]}, cache: {'belanja': [susu]})),
      act: (c) => c.load(),
      expect: () => [
        const TodoListsState(lists: {'belanja': [susu]}, status: LoadStatus.ready, stale: true),
        const TodoListsState(lists: {'belanja': [susu, telur]}, status: LoadStatus.ready),
      ],
    );

    blocTest<TodoListsCubit, TodoListsState>(
      'nothing cached and offline: failed',
      build: () {
        final r = fakeRepo({});
        when(r.fetch).thenAnswer((_) async => null);
        return r.let(TodoListsCubit.new);
      },
      act: (c) => c.load(),
      expect: () => [const TodoListsState(status: LoadStatus.failed)],
    );

    test('re-opening: the first shown state already has the arranged order, meta and tag colours', () async {
      final r = fakeRepo({'a': [susu], 'b': [telur]}, cache: {'a': [susu], 'b': [telur]});
      // what the last visit learned, kept on the device
      when(r.cachedOrder).thenAnswer((_) async => const ['b', 'a']);
      when(r.cachedTags).thenAnswer((_) async => const {'kerja': '#64B5F6'});
      when(r.cachedMeta).thenAnswer((_) async => const {'b': TodoMeta(tags: ['kerja'])});
      // the network answers late
      when(r.order).thenAnswer((_) => Future.delayed(const Duration(milliseconds: 50), () => const ['b', 'a']));
      when(r.tags).thenAnswer((_) => Future.delayed(const Duration(milliseconds: 50), () => const {'kerja': '#64B5F6'}));
      when(r.meta).thenAnswer((_) => Future.delayed(const Duration(milliseconds: 50), () => const {'b': TodoMeta(tags: ['kerja'])}));
      final c = TodoListsCubit(r);
      final first = c.stream.firstWhere((s) => s.status == LoadStatus.ready);
      unawaited(c.load());
      final s = await first;
      expect(s.visible.map((e) => e.key), ['b', 'a'], reason: 'no jump when the order arrives');
      expect(s.meta['b']?.tags, ['kerja'], reason: 'chips there from the start');
      expect(s.tags['kerja'], '#64B5F6', reason: 'colours there from the start');
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });

    test('a list\'s meta changes from its page: shown at once and saved', () async {
      final r = fakeRepo({'b': [susu]});
      final c = TodoListsCubit(r);
      await c.load();
      await c.setMeta('b', const TodoMeta(desc: 'tiap awal bulan'));
      expect(c.state.meta['b']?.desc, 'tiap awal bulan');
      verify(() => r.saveMeta({'b': const TodoMeta(desc: 'tiap awal bulan')})).called(1);
      await c.setMeta('b', const TodoMeta());
      expect(c.state.meta.containsKey('b'), isFalse, reason: 'an empty meta is dropped');
    });

    test('empty lists are hidden', () {
      const s = TodoListsState(lists: {'belanja': [susu, TodoItem('roti')], 'todo': [TodoItem('beli susu ibu')], 'kosong': []});
      expect(s.visible.map((e) => e.key), ['belanja', 'todo']);
    });

    test('each tab knows when it is empty', () {
      const s = TodoListsState(lists: {'belanja': [susu]});
      expect(s.hasAny(done: false), isTrue);
      expect(s.hasAny(done: true), isFalse);
      final all = s.copyWith(lists: {'belanja': [const TodoItem('susu', done: true)]});
      expect(all.hasAny(done: false), isFalse);
      expect(all.hasAny(done: true), isTrue);
    });

    test('lists follow the arranged order; a move in one tab keeps the other tab in place', () async {
      final r = fakeRepo({});
      when(() => r.saveOrder(any())).thenAnswer((_) async => true);
      const done = TodoItem('x', done: true), open = TodoItem('y');
      final c = TodoListsCubit(r);
      c.emit(const TodoListsState(lists: {'a': [open], 'b': [done], 'c': [open], 'd': [open]}, order: ['d']));
      expect(c.state.visible.map((e) => e.key), ['d', 'a', 'b', 'c'], reason: 'arranged first, the rest as the server has them');
      await c.reorder(['d', 'a', 'c'], 2, 0); // open tab: c to the top
      expect(c.state.visible.map((e) => e.key), ['c', 'd', 'b', 'a'], reason: 'b (done tab) keeps its slot');
      verify(() => r.saveOrder(['c', 'd', 'b', 'a'])).called(1);
    });

    test('one list open at a time', () {
      final c = TodoListsCubit(fakeRepo({}));
      c.toggle('belanja');
      expect(c.state.open, 'belanja');
      c.toggle('kerjaan');
      expect(c.state.open, 'kerjaan');
      c.toggle('kerjaan');
      expect(c.state.open, isNull);
    });

    test('a tag saves to the account and can be recoloured', () async {
      final r = fakeRepo({});
      final c = TodoListsCubit(r);
      expect(await c.createTag('kerja', '#64B5F6'), isTrue);
      expect(c.state.tags, {'kerja': '#64B5F6'});
      expect(await c.recolorTag('kerja', '#E57373'), isTrue);
      expect(c.state.tags, {'kerja': '#E57373'});
      expect(await c.recolorTag('tidak ada', '#000000'), isFalse);
      verify(() => r.saveTags({'kerja': '#E57373'})).called(1);
    });

    test('a list just made shows while empty, once', () {
      const s = TodoListsState(lists: {'belanja': [susu], 'kosong': []}, created: 'kosong');
      expect(s.visible.map((e) => e.key), ['belanja', 'kosong']);
      expect(s.copyWith(lists: {'belanja': [susu], 'kosong': [susu]}).visible.map((e) => e.key), ['belanja', 'kosong']);
    });

    test('a new parent keeps its own deadline and tags', () async {
      final r = fakeRepo({});
      final c = TodoListsCubit(r);
      final at = DateTime(2026, 12, 1, 9);
      await c.create('proyek', due: at, tags: const ['kerja']);
      expect(c.state.open, 'proyek');
      expect(c.state.meta['proyek']!.due, at);
      expect(c.state.meta['proyek']!.tags, ['kerja']);
      verify(() => r.saveMeta(any())).called(1);
    });

    test('deleting a tag strips it from every task and keeps the others', () async {
      final c = TodoListsCubit(fakeRepo({}));
      c.emit(
        const TodoListsState(
          lists: {
            'a': [TodoItem('x', tags: ['kerja', 'rumah']), TodoItem('y', tags: ['rumah'])],
          },
          tags: {'kerja': '#64B5F6', 'rumah': '#81C784'},
        ),
      );
      expect(await c.deleteTag('kerja'), isTrue);
      expect(c.state.tags, {'rumah': '#81C784'});
      expect(c.state.lists['a']!.map((i) => i.tags), [['rumah'], ['rumah']]);
    });
  });
  group('TodoListCubit', () {
    setUpAll(() => registerFallbackValue((List<TodoItem> l) => l));

    blocTest<TodoListCubit, TodoListState>(
      'add shows at once and saves on the server copy',
      build: () => TodoListCubit(repo: fakeRepo({'belanja': [susu]}), calendar: MockCalendar(), name: 'belanja'),
      seed: () => const TodoListState(items: [susu]),
      act: (c) => c.add(' roti '),
      expect: () => [
        const TodoListState(items: [susu, TodoItem('roti')]),
      ],
    );

    test('a task remembers who made it', () {
      final item = TodoItem(
        'x',
        due: DateTime(2026, 1, 2),
        tags: const ['kerja'],
        by: 'sora',
        children: [TodoItem('y', done: true, due: DateTime(2026, 1, 3))],
      );
      expect(TodoItem.fromJson(item.toJson()), item);
      expect(TodoItem('y').toJson(), 'y', reason: 'the owner leaves no by field');
    });

    test('a parent check marks its subtasks too', () async {
      final server = {
        'b': [
          TodoItem('a', children: const [TodoItem('x'), TodoItem('y')]),
        ],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      await c.setAllSub(c.state.items.single, true);
      expect(server['b']!.single.done, isTrue);
      expect(server['b']!.single.children.every((e) => e.done), isTrue);
    });

    test('subtasks reorder within their parent', () async {
      final server = {
        'b': [
          TodoItem('a', children: const [TodoItem('x'), TodoItem('y'), TodoItem('z')]),
        ],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      await c.reorderSub(c.state.items.single, 2, 0);
      expect(server['b']!.single.children.map((e) => e.text), ['z', 'x', 'y']);
    });

    test('subtasks nest one level and save', () async {
      final server = {'b': [susu]};
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      await c.addSub(susu, 'kecil', tags: const ['kerja']);
      expect(c.state.items.single.children.single.text, 'kecil');
      expect(server['b']!.single.children.single.tags, ['kerja']);
      await c.toggleSub(c.state.items.single, c.state.items.single.children.single);
      expect(server['b']!.single.children.single.done, isTrue);
      await c.renameSub(c.state.items.single, c.state.items.single.children.single, 'lebih kecil');
      expect(server['b']!.single.children.single.text, 'lebih kecil');
      await c.removeSub(c.state.items.single, c.state.items.single.children.single);
      expect(server['b']!.single.children, isEmpty);
    });

    test('attachments add and remove at any depth, and save', () async {
      final server = {
        'b': [const TodoItem('proyek', children: [TodoItem('desain')])],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      const pdf = TodoAttachment(id: 'f1', name: 'brief.pdf', mime: 'application/pdf');
      const link = TodoAttachment(url: 'https://x.id', name: 'referensi');
      await c.addAttachmentAt(['proyek'], pdf);
      await c.addAttachmentAt(['proyek', 'desain'], link);
      expect(server['b']!.single.attachments, [pdf]);
      expect(server['b']!.single.children.single.attachments, [link]);
      await c.removeAttachmentAt(['proyek'], pdf);
      expect(server['b']!.single.attachments, isEmpty);
      expect(server['b']!.single.children.single.attachments, [link], reason: 'the subtask keeps its own');
    });

    test('a description saves at any depth; an empty one removes it', () async {
      final server = {
        'b': [const TodoItem('proyek', children: [TodoItem('desain')])],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      await c.setDescAt(['proyek', 'desain'], '  pakai Figma  ');
      expect(server['b']!.single.children.single.desc, 'pakai Figma');
      await c.setDescAt(['proyek', 'desain'], '   ');
      expect(server['b']!.single.children.single.desc, '');
    });

    test('add saves the chosen due and tags', () async {
      final server = {'b': <TodoItem>[]};
      final cal = MockCalendar();
      when(() => cal.remind(any(), any())).thenAnswer((_) async => true);
      final c = TodoListCubit(repo: fakeRepo(server), calendar: cal, name: 'b');
      final at = DateTime(2026, 11, 25, 9);
      await c.add('bayar', due: at, tags: const ['kerja']);
      expect(server['b']!.single, TodoItem('bayar', due: at, tags: const ['kerja']));
      verify(() => cal.remind('bayar', at)).called(1);
      await c.add('tanpa tenggat', tags: const ['rumah']);
      expect(server['b']![1].due, isNull, reason: 'the due date stays optional');
      expect(server['b']![1].tags, ['rumah']);
    });

    blocTest<TodoListCubit, TodoListState>(
      'a failed save rolls back and says so',      build: () => TodoListCubit(repo: fakeRepo({'belanja': [susu]}, failSaves: true), calendar: MockCalendar(), name: 'belanja'),
      seed: () => const TodoListState(items: [susu]),
      act: (c) => c.toggle(susu),
      expect: () => [
        const TodoListState(items: [TodoItem('susu', done: true)]),
        const TodoListState(items: [susu], message: TodoListCubit.saveFailed, messageId: 1),
      ],
    );

    test('a change made elsewhere meanwhile is kept', () async {
      final server = {
        'belanja': [susu, telur],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'belanja');
      await c.load();
      server['belanja'] = [susu, telur, const TodoItem('dari Sora')];
      await c.toggle(susu);
      expect(c.state.items.map((i) => i.text), ['susu', 'telur', 'dari Sora']);
      expect(c.state.items.first.done, isTrue);
    });

    test('quick taps: each change saves in order, the screen never jumps back', () async {
      final server = {
        'belanja': [susu],
      };
      // like the real one: reads the server copy, then the network takes a while before the save lands
      final r = MockRepo();
      when(r.cached).thenAnswer((_) async => null);
      when(() => r.update(any(), any())).thenAnswer((inv) async {
        final change = inv.positionalArguments[1] as List<TodoItem> Function(List<TodoItem>);
        final next = change([...server['belanja']!]);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return server['belanja'] = next;
      });
      final c = TodoListCubit(repo: r, calendar: MockCalendar(), name: 'belanja', items: const [susu]);
      final seen = <bool>[];
      final sub = c.stream.listen((s) => seen.add(s.items.first.done));
      final taps = [c.toggle(c.state.items.first)];
      taps.add(c.toggle(c.state.items.first));
      taps.add(c.toggle(c.state.items.first));
      await Future.wait(taps);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(server['belanja']!.first.done, isTrue, reason: 'three taps: done');
      expect(c.state.items.first.done, isTrue);
      expect(seen.skip(3), everyElement(isTrue), reason: 'after the taps the screen stays on the last one');
    });

    test('all done marks every item, also one added elsewhere meanwhile', () async {
      final server = {
        'belanja': [susu, telur],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'belanja');
      await c.load();
      server['belanja'] = [susu, telur, const TodoItem('dari Sora')];
      await c.setAllDone(true);
      expect(c.state.items.every((i) => i.done), isTrue);
      expect(c.state.items.length, 3);
    });

    test('undo puts a removed item back in its place, once', () async {
      final server = {
        'b': [susu, telur, const TodoItem('roti')],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b', items: server['b']!);
      await c.remove(telur);
      await c.restore(telur, 1);
      await c.restore(telur, 1);
      expect(server['b']!.map((i) => i.text), ['susu', 'telur', 'roti']);
      expect(c.state.items.map((i) => i.text), ['susu', 'telur', 'roti']);
    });

    test('rename, remove, reorder', () async {
      final server = {
        'b': [susu, telur, const TodoItem('roti')],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.load();
      await c.rename(telur, 'telur ayam');
      await c.reorder(2, 0);
      expect(server['b']!.map((i) => i.text), ['roti', 'susu', 'telur ayam']);
      await c.remove(server['b']!.first);
      expect(c.state.items.map((i) => i.text), ['susu', 'telur ayam']);
    });

    test('a due time saves and reminds; without the calendar it says how to connect', () async {
      final cal = MockCalendar();
      when(() => cal.remind(any(), any())).thenAnswer((_) async => false);
      registerFallbackValue(DateTime(2026));
      final c = TodoListCubit(repo: fakeRepo({'t': [susu]}), calendar: cal, name: 't');
      await c.load();
      final at = DateTime(2026, 11, 25, 9);
      await c.setDue(susu, at);
      expect(c.state.items.single.due, at);
      verify(() => cal.remind('susu', at)).called(1);
      expect(c.state.message, TodoListCubit.needCalendar);
      await c.setDue(c.state.items.single, DateTime(2026, 12, 31), withTime: false);
      verifyNever(() => cal.remind('susu', DateTime(2026, 12, 31)));
    });

    test('deleting the list empties it on the server and closes the page', () async {
      final server = {
        'b': [susu],
      };
      final c = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
      await c.deleteList();
      expect(server['b'], isEmpty);
      expect(c.state.deleted, isTrue);
    });
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
