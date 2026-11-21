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
    return r;
  }

  setUpAll(() => registerFallbackValue(const Memo()));

  test('a memo reads and writes the server shape', () {
    final m = Memo.fromJson({'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect((m.title, m.body, m.pinned, m.updated), ('Ide', 'a\nb', true, 5));
    expect(m.toJson(), {'title': 'Ide', 'body': 'a\nb', 'pinned': true, 'updated': 5});
    expect(Memo.fromJson({'body': 'x'}).toJson(), {'body': 'x', 'updated': 0});
    expect((parkir.heading, rapat.preview), ('nomor parkir B2', 'budget Q1\nhire'));
  });

  test('pinned first, then newest; search covers titles and bodies', () async {
    final c = NotesCubit(repo())..search('');
    await c.load();
    expect(c.state.shown.map((e) => e.value.heading), ['Ide', 'nomor parkir B2', 'Rapat']);
    c.search('HIRE budget');
    expect(c.state.shown.map((e) => e.key), ['a']);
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
}
