import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  group('archived conversations', () {
    late MockApiClient api;
    late SessionsRepository repo;
    setUp(() {
      api = MockApiClient();
      repo = SessionsRepository(api);
    });

    Map<String, Object?> stored({bool archived = false}) => {
      'started': 1,
      'updated': 2,
      'device': 'HP',
      'title': 'Cari Kafe',
      'turns': [
        {'role': 'user', 'text': 'cari kafe'},
      ],
      if (archived) 'archived': true,
    };

    test('the first page is kept for the next visit, the archive apart', () async {
      when(() => api.get('/sessions/page?limit=30&archived=0')).thenAnswer(
        (_) async => ApiResponse(200, {
          'items': [
            {'id': 'a', 'title': 'Kemarin', 'updated': 2, 'device': 'HP', 'archived': false},
          ],
          'next_cursor': '2|a',
        }),
      );
      expect(await repo.page(), isNotNull);
      expect(repo.pageSnapshot()!.single.id, 'a');
      expect(repo.pageSnapshot(archived: true), isNull);
      repo.forget();
      expect(repo.pageSnapshot(), isNull, reason: 'another account must not see it');
    });

    test('archiving rewrites the whole stored object with archived: true', () async {
      final session = stored();
      // archiving reads the stored object fresh (force), so a stale cache cannot overwrite newer turns
      when(() => api.get('/sessions', force: any(named: 'force'))).thenAnswer((_) async => ApiResponse(200, {'a': session}));
      when(() => api.send('PUT', '/sessions', body: any(named: 'body')))
          .thenAnswer((_) async => const ApiResponse(200, {}));
      expect(await repo.setArchived('a', true), isTrue);
      final sent = verify(() => api.send('PUT', '/sessions', body: captureAny(named: 'body'))).captured.single as Map;
      expect(sent['a'], {...session, 'archived': true});
    });

    test('deleting sends null for the id', () async {
      when(() => api.send('PUT', '/sessions', body: any(named: 'body')))
          .thenAnswer((_) async => const ApiResponse(200, {}));
      expect(await repo.delete('a'), isTrue);
      final sent = verify(() => api.send('PUT', '/sessions', body: captureAny(named: 'body'))).captured.single as Map;
      expect(sent, {'a': null});
    });
  });
}
