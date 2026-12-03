import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  test('a page of conversations arrives without their turns', () async {
    final api = MockApiClient();
    when(() => api.get('/sessions/page?limit=30&archived=0')).thenAnswer(
      (_) async => ApiResponse(200, {
        'items': [
          {'id': 'b', 'title': 'Kemarin', 'updated': 2, 'device': 'HP', 'archived': false},
          {'id': 'a', 'title': 'Tadi', 'updated': 1, 'device': 'HP', 'archived': true},
        ],
        'next_cursor': '2|a',
      }),
    );
    final page = await SessionsRepository(api).page();
    expect(page!.items.map((s) => s.id), ['b', 'a']);
    expect(page.items.first.title, 'Kemarin');
    expect(page.items.last.archived, isTrue);
    expect(page.next, '2|a');
  });

  test('the cursor and the archive filter go with the request', () async {
    final api = MockApiClient();
    when(() => api.get('/sessions/page?limit=10&archived=1&cursor=9%7Csora-1')).thenAnswer(
      (_) async => ApiResponse(200, {'items': [], 'next_cursor': null}),
    );
    final page = await SessionsRepository(api).page(archived: true, cursor: '9|sora-1', limit: 10);
    expect(page!.items, isEmpty);
    expect(page.next, isNull);
  });

  test('offline: no page, so the list keeps what it already shows', () async {
    final api = MockApiClient();
    when(() => api.get(any())).thenAnswer((_) async => const ApiResponse(0, null));
    expect(await SessionsRepository(api).page(), isNull);
  });
}
