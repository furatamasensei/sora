import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yui_companion/features/notes/bloc/notes_cubit.dart';
import 'package:yui_companion/features/notes/data/memo.dart';
import 'package:yui_companion/features/notes/data/notes_repository.dart';
import 'package:yui_companion/core/load_status.dart';

class MockNotes extends Mock implements NotesRepository {}

void main() {
  final clock = DateTime.fromMillisecondsSinceEpoch(1795000000000);
  const rapat = Memo(title: 'Rapat', body: 'budget Q1\nhire', updated: 1);
  const ide = Memo(title: 'Ide', body: 'kacamata murah', updated: 2, pinned: true);
  const parkir = Memo(body: 'nomor parkir B2', updated: 3);

  MockNotes repo({bool fail = false}) {
    final r = MockNotes();
    when(r.cached).thenAnswer((_) async => null);
    when(r.fetch).thenAnswer((_) async => (memos: {'a': rapat, 'b': ide, 'c': parkir}, stale: false));
    when(() => r.save(any(), any())).thenAnswer((_) async => !fail);
    when(() => r.saveAll(any())).thenAnswer((_) async => !fail);
    return r;
  }

  setUpAll(() {
    registerFallbackValue(const Memo());
    registerFallbackValue(<String, Memo?>{});
  });

  test('a memo reads and writes the server shape', () {
    final m = Memo.fromJson({'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect((m.title, m.body, m.pinned, m.updated), ('Ide', 'a\nb', true, 5));
    expect(m.toJson(), {'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect(Memo.fromJson({'body': 'x'}).toJson(), {'body': 'x', 'updated': 0});
    expect((parkir.heading, rapat.preview), ('nomor parkir B2', 'budget Q1\nhire'));
  });

  test('pinned first, then newest', () async {
    final c = NotesCubit(repo());
    await c.load();
    expect(c.state.shown.map((e) => e.value.heading), ['Ide', 'nomor parkir B2', 'Rapat']);
  });

  blocTest<NotesCubit, NotesState>(
    'save stamps the time and shows at once',
    build: () => NotesCubit(repo(), clock: () => clock),
    seed: () => const NotesState(memos: {'a': rapat}, status: LoadStatus.ready),
    act: (c) => c.save('a', rapat.copyWith(body: 'baru')),
    expect: () => [
      NotesState(memos: {'a': rapat.copyWith(body: 'baru', updated: 1795000000)}, status: LoadStatus.ready),
    ],
  );

  blocTest<NotesCubit, NotesState>(
    'a failed delete puts the note back and says so',
    build: () => NotesCubit(repo(fail: true)),
    seed: () => const NotesState(memos: {'a': rapat}, status: LoadStatus.ready),
    act: (c) => c.delete('a'),
    expect: () => [
      const NotesState(status: LoadStatus.ready),
      const NotesState(memos: {'a': rapat}, status: LoadStatus.ready, message: NotesCubit.saveFailed, messageId: 1),
    ],
  );

  test('an empty new note and an unchanged note are not saved', () async {
    final r = repo();
    final c = NotesCubit(r);
    await c.load();
    await c.save(c.newId(), const Memo());
    await c.save('a', rapat);
    verifyNever(() => r.save(any(), any()));
  });

  group('folders', () {
    const kerja = Memo(title: 'Kerja', folder: true, updated: 9);
    const proyek = Memo(title: 'Proyek', folder: true, inFolder: 'k', updated: 9);
    const arsip = Memo(title: 'Arsip', folder: true, updated: 1);
    final tree = <String, Memo>{
      'k': kerja,
      'p': proyek,
      'r': arsip,
      'a': rapat.copyWith(inFolder: () => 'k'),
      'b': ide,
      'c': parkir,
      'o': const Memo(body: 'yatim', inFolder: 'gone', updated: 4),
    };
    NotesState at(String? folder) => NotesState(memos: tree, status: LoadStatus.ready, folder: folder);

    test('folders first by name, then pinned, then newest; a missing parent means the top', () {
      expect(at(null).children(null).map((e) => e.key), ['r', 'k', 'b', 'o', 'c']);
      expect(at(null).children('k').map((e) => e.key), ['p', 'a']);
      expect(at('k').shown.map((e) => e.key), ['p', 'a']);
    });

    test('folders moved into each other (two devices) show at the top, with what they hold', () {
      final loop = NotesState(
        memos: {
          'x': const Memo(title: 'X', folder: true, inFolder: 'y'),
          'y': const Memo(title: 'Y', folder: true, inFolder: 'x'),
          'n': const Memo(body: 'isi', inFolder: 'x'),
        },
      );
      expect(loop.children(null).map((e) => e.key), ['x', 'y']);
      expect(loop.children('x').map((e) => e.key), ['n']);
      expect(loop.path('x').map((e) => e.key), ['x']);
    });

    test('a search shows matching notes from every folder, not folders; every word must match', () {
      final s = at('k').copyWith(query: 'BUDGET rapat');
      expect(s.shown.map((e) => e.key), ['a']);
      expect(at(null).copyWith(query: 'kerja').shown, isEmpty);
      expect(at(null).copyWith(query: '  ').shown.map((e) => e.key), at(null).shown.map((e) => e.key));
    });

    test('starred folders come first, then by name', () {
      final s = NotesState(memos: {...tree, 'p': proyek.copyWith(inFolder: () => null, pinned: true)});
      expect(s.children(null).take(3).map((e) => e.key), ['p', 'r', 'k']);
    });

    test('colour and star save one folder each and keep updated', () async {
      final r = repo();
      final c = NotesCubit(r)..emit(at(null));
      await c.setColor('k', '#E57373');
      await c.star('k', true);
      expect(c.state.memos['k'], kerja.copyWith(color: () => '#E57373', pinned: true));
      final calls = verify(() => r.saveAll(captureAny())).captured.cast<Map<String, Memo?>>();
      expect(calls.map((m) => m.keys.toList()), [['k'], ['k']]);
    });

    test('path runs from the top to the folder', () {
      expect(at(null).path('p').map((e) => e.key), ['k', 'p']);
      expect(at(null).path(null), isEmpty);
    });

    test('a folder cannot go into itself or below itself', () {
      final s = at(null);
      expect(s.canMove('k', 'k'), isFalse);
      expect(s.canMove('k', 'p'), isFalse);
      expect(s.canMove('p', null), isTrue);
      expect(s.canMove('a', 'p'), isTrue);
      expect(s.canMove('a', 'k'), isFalse, reason: 'already there');
    });

    test('createFolder puts both notes in a new folder in the current one, in one save', () async {
      final r = repo();
      final c = NotesCubit(r, clock: () => clock)..emit(at('k'));
      final id = await c.createFolder('Ide', ['a', 'p']);
      final saved = verify(() => r.saveAll(captureAny())).captured.single as Map<String, Memo?>;
      expect(saved.keys, unorderedEquals([id, 'a', 'p']));
      expect(saved[id], const Memo(title: 'Ide', folder: true, inFolder: 'k', updated: 1795000000));
      expect(c.state.memos['a']!.inFolder, id);
      expect(c.state.memos['a']!.updated, 1, reason: 'moving is not an edit');
    });

    test('moving a folder below itself changes nothing', () async {
      final r = repo();
      final c = NotesCubit(r)..emit(at(null));
      await c.move(['k'], 'p');
      verifyNever(() => r.saveAll(any()));
      expect(c.state.memos, tree);
    });

    test('rename keeps updated', () async {
      final c = NotesCubit(repo())..emit(at(null));
      await c.rename('k', 'Kantor');
      expect(c.state.memos['k'], kerja.copyWith(title: 'Kantor'));
    });

    test('deleting a folder moves its direct children to its parent', () async {
      final r = repo();
      final c = NotesCubit(r)..emit(at(null));
      await c.deleteFolder('k');
      expect(c.state.memos.containsKey('k'), isFalse);
      expect(c.state.memos['p']!.inFolder, isNull);
      expect(c.state.memos['a']!.inFolder, isNull);
      final saved = verify(() => r.saveAll(captureAny())).captured.single as Map<String, Memo?>;
      expect(saved['k'], isNull);
    });

    test('a failed move rolls back and says so', () async {
      final c = NotesCubit(repo(fail: true))..emit(at(null));
      await c.move(['c'], 'r');
      expect(c.state.memos, tree);
      expect(c.state.message, NotesCubit.saveFailed);
    });

    test('opening a folder sets the current folder', () {
      final c = NotesCubit(repo())..emit(at(null));
      c.open('k');
      expect(c.state.folder, 'k');
      c.open(null);
      expect(c.state.folder, isNull);
    });
  });
}
