import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/load_status.dart';
import 'package:sora/features/memory/bloc/instructions_cubit.dart';
import 'package:sora/features/memory/bloc/memory_cubit.dart';
import 'package:sora/features/memory/data/memory_fact.dart';
import 'package:sora/features/memory/data/memory_repository.dart';

import '../../support/memory_server.dart';

void main() {
  test('the page opens with the prefetched facts, no loading', () async {
    final repo = MemoryRepository(memoryApi(MemoryStore()));
    await repo.prefetch();
    final cubit = MemoryCubit(repo);
    expect(cubit.state.status, LoadStatus.ready);
    expect(cubit.state.facts.map((f) => f.text), ['namanya Donny', 'suka kopi tanpa gula']);
  });

  test('a deleted fact goes at once; a failed save brings it back and says so', () async {
    final store = MemoryStore();
    final repo = MemoryRepository(memoryApi(store));
    await repo.fetch();
    final cubit = MemoryCubit(repo);
    final first = cubit.state.facts.first;
    await cubit.delete(first);
    expect(cubit.state.facts.map((f) => f.id), isNot(contains(first.id)));

    store.failWrites = true;
    final second = cubit.state.facts.first;
    await cubit.delete(second);
    expect(cubit.state.facts.map((f) => f.id), contains(second.id), reason: 'rolled back');
    expect(cubit.state.message, isNotNull);
  });

  test('forget all empties the list and the server', () async {
    final store = MemoryStore();
    final repo = MemoryRepository(memoryApi(store));
    await repo.fetch();
    final cubit = MemoryCubit(repo);
    await cubit.deleteAll();
    expect(cubit.state.facts, isEmpty);
    expect(store.facts, isEmpty);
  });

  test('one more fact is kept in order by its created time', () async {
    final repo = MemoryRepository(memoryApi(MemoryStore()));
    await repo.fetch();
    final cubit = MemoryCubit(repo);
    expect(await repo.save('f3', const MemoryFact(id: 'f3', text: 'guru', created: 9)), true);
    await cubit.load();
    expect(cubit.state.facts.first.id, 'f3');
  });

  test('instructions start from the account and save a moment after typing', () async {
    final store = MemoryStore()..settings['about'] = 'Aku Donny.';
    final repo = MemoryRepository(memoryApi(store));
    await repo.fetch();
    final cubit = InstructionsCubit(repo, saveDelay: const Duration(milliseconds: 1));
    expect(cubit.state.about, 'Aku Donny.');
    cubit.setStyle('Jawab singkat.');
    expect(cubit.state.saved, false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cubit.state.saved, true);
    expect(store.settings['style'], 'Jawab singkat.');
    expect(store.settings['about'], 'Aku Donny.', reason: 'the other field is sent with it');

    cubit.setAbout('Aku Donny, di Nganjuk.');
    await cubit.saveNow();
    expect(cubit.state.saved, true);
    expect(store.settings['about'], 'Aku Donny, di Nganjuk.');
  });

  test('a failed instruction save says so and keeps the text', () async {
    final repo = MemoryRepository(memoryApi(_Offline()));
    await repo.fetch();
    final cubit = InstructionsCubit(repo, saveDelay: const Duration(milliseconds: 1));
    cubit.setAbout('Aku Donny.');
    await cubit.saveNow();
    expect(cubit.state.message, isNotNull);
    expect(cubit.state.about, 'Aku Donny.');
  });
}

/// A server that refuses every write.
class _Offline extends MemoryStore {
  @override
  (int, Object?) handle(String method, String path, Object? body) => method == 'PUT' ? (500, {'error': 'server'}) : super.handle(method, path, body);
}
