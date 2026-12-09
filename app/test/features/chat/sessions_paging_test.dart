import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  test('a reload shows the last drawer page at once, before the server answers; signing out forgets it', () async {
    SharedPreferences.setMockInitialValues({});
    final api = MockApiClient();
    when(() => api.get('/sessions/page?limit=30&archived=0')).thenAnswer(
      (_) async => ApiResponse(200, {
        'items': [
          {'id': 'b', 'title': 'Kemarin', 'updated': 2, 'device': 'HP', 'archived': false},
        ],
        'next_cursor': '2|b',
      }),
    );
    await SessionsRepository(api).page();
    await Future<void>.delayed(const Duration(milliseconds: 20)); // the copy is saved in the background

    final reloaded = SessionsRepository(MockApiClient());
    final updates = <bool>[];
    reloaded.pageUpdates.listen(updates.add);
    await reloaded.restore();
    expect(reloaded.pageSnapshot()!.map((s) => (s.id, s.title)), [('b', 'Kemarin')]);
    expect(reloaded.firstPage()!.next, '2|b');
    await Future<void>.delayed(Duration.zero);
    expect(updates, [false], reason: 'the open drawer shows it');

    reloaded.forget();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final next = SessionsRepository(MockApiClient());
    await next.restore();
    expect(next.pageSnapshot(), isNull, reason: 'the next account never sees these');
  });
}
