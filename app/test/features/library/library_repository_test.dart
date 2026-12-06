import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/library/data/library_repository.dart';

import '../../support/fake_server.dart';

void main() {
  test('a page of pictures reads its ids, times and the next cursor', () async {
    final asked = <String>[];
    final repo = LibraryRepository(
      apiOn(
        ScriptedServer((method, path, _) {
          asked.add('$method $path');
          return (
            200,
            {
              'items': [
                {'id': 'a1', 'created': 100},
                {'id': 'a2', 'created': 99},
              ],
              'next_cursor': '99',
            },
          );
        }),
      ),
    );
    final page = await repo.page(limit: 2);
    expect(page!.items.map((i) => i.src), ['att:a1', 'att:a2']);
    expect(page.items.first.created, 100);
    expect(page.next, '99');
    expect(asked.single, 'GET /library?limit=2');
    final next = await repo.page(cursor: '99', limit: 2);
    expect(asked.last, 'GET /library?limit=2&cursor=99');
    expect(next!.items.length, 2);
  });

  test('an unreadable page is null, not an empty library', () async {
    final repo = LibraryRepository(apiOn(ScriptedServer((_, _, _) => (500, {'error': 'server'}))));
    expect(await repo.page(), isNull);
  });

  test('a page of decks reads its title, link, slide ids and the next cursor', () async {
    final asked = <String>[];
    final repo = LibraryRepository(
      apiOn(
        ScriptedServer((method, path, _) {
          asked.add('$method $path');
          return (
            200,
            {
              'items': [
                {
                  'id': 'd1',
                  'title': 'Rencana Q1',
                  'url': 'https://docs.google.com/presentation/d/d1/edit',
                  'slides': ['s1', 's2', 's3'],
                  'created': 100,
                },
              ],
              'next_cursor': '100',
            },
          );
        }),
      ),
    );
    final page = await repo.decks(limit: 30);
    expect(page!.items.single.title, 'Rencana Q1');
    expect(page.items.single.url, 'https://docs.google.com/presentation/d/d1/edit');
    expect(page.items.single.slides, ['s1', 's2', 's3']);
    expect(page.items.single.count, 3);
    expect(page.items.single.cover, 'att:s1');
    expect(page.items.single.created, 100);
    expect(page.next, '100');
    expect(asked.single, 'GET /library?kind=presentation&limit=30');
    await repo.decks(cursor: '100', limit: 30);
    expect(asked.last, 'GET /library?kind=presentation&limit=30&cursor=100');
  });

  test('an unreadable page of decks is null, not an empty library', () async {
    final repo = LibraryRepository(apiOn(ScriptedServer((_, _, _) => (500, {'error': 'server'}))));
    expect(await repo.decks(), isNull);
  });
}
