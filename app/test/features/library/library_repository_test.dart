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
}
