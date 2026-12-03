import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/memory/data/memory_fact.dart';
import 'package:sora/features/memory/data/memory_repository.dart';

import '../../support/memory_server.dart';

void main() {
  test('prefs bring the instructions, the switch and the facts, newest first', () async {
    final store = MemoryStore()..settings.addAll({'about': 'Aku Donny.', 'style': 'Singkat.', 'remember': false});
    final repo = MemoryRepository(memoryApi(store));
    await repo.prefetch();
    expect(repo.prefs?.about, 'Aku Donny.');
    expect(repo.prefs?.style, 'Singkat.');
    expect(repo.prefs?.remember, false);
    expect(repo.snapshot!.map((f) => f.id), ['f1', 'f2']);
  });

  test('a fresh account remembers by default with nothing written', () async {
    final repo = MemoryRepository(memoryApi(MemoryStore()..settings.clear()));
    await repo.fetch();
    expect(repo.prefs?.remember, true, reason: 'no switch saved yet');
    expect(repo.prefs?.about, '');
  });

  test('saving one fact keeps the others, null forgets it, and all of them can go at once', () async {
    final store = MemoryStore();
    final repo = MemoryRepository(memoryApi(store));
    await repo.fetch();
    final added = const MemoryFact(id: 'f3', text: 'tinggal di Nganjuk', created: 3);
    expect(await repo.save(added.id, added), true);
    expect(repo.snapshot!.map((f) => f.id), ['f3', 'f1', 'f2']);
    expect(await repo.save('f2', null), true);
    expect(repo.snapshot!.map((f) => f.id), ['f3', 'f1']);
    expect(await repo.forgetAll(), true);
    expect(repo.snapshot, isEmpty);
    expect(store.facts, isEmpty);
  });

  test('prefs save only what changed and update the known copy', () async {
    final store = MemoryStore();
    final repo = MemoryRepository(memoryApi(store));
    await repo.fetch();
    expect(await repo.savePrefs(remember: false), true);
    expect(store.writes.last, {'remember': false});
    expect(repo.prefs?.remember, false);
    expect(await repo.savePrefs(style: 'Pakai bahasa santai.'), true);
    expect(store.writes.last, {'style': 'Pakai bahasa santai.'});
    expect(repo.prefs?.about, '', reason: 'the other fields stay as they were');
  });

  test('sign-out forgets the snapshot, so the next account never sees it', () async {
    final repo = MemoryRepository(memoryApi(MemoryStore()));
    await repo.fetch();
    repo.forget();
    expect(repo.snapshot, isNull);
    expect(repo.prefs, isNull);
  });
}
