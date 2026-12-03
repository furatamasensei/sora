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

    test('list keeps only the requested side and carries the archived flag', () async {
      when(() => api.get('/sessions')).thenAnswer(
        (_) async => ApiResponse(200, {'a': stored(archived: true), 'b': stored()}),
      );
      final active = await repo.list();
      expect(active!.map((s) => s.id), ['b']);
      expect(active.single.archived, isFalse);
      final archived = await repo.list(archived: true);
      expect(archived!.map((s) => s.id), ['a']);
      expect(archived.single.archived, isTrue);
    });

    test('archiving rewrites the whole stored object with archived: true', () async {
      final session = stored();
      when(() => api.get('/sessions')).thenAnswer((_) async => ApiResponse(200, {'a': session}));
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

  test('conversations listed by last activity, titled by the first thing said, empty ones left out', () {
    final list = SessionsRepository.summarize({
      'old': {
        'started': 1,
        'updated': 50,
        'device': 'laptop',
        'turns': [
          {'role': 'user', 'text': 'kemarin dibuka lagi'},
          {'role': 'assistant', 'text': 'ok'},
        ],
      },
      'new': {
        'started': 40,
        'device': 'HP',
        'turns': [
          {'role': 'user', 'text': 'x' * 80},
        ],
      },
      'empty': {'started': 99, 'device': 'HP', 'turns': []},
    });
    expect(list.map((s) => s.id), ['old', 'new'], reason: 'reopened old talk first (updated 50 > started 40)');
    expect(list.first.title, 'kemarin dibuka lagi');
    expect(list.last.title.length, 60, reason: 'long first messages are trimmed');
    expect(list.last.updated, 40, reason: 'no updated: its start');
  });

  test("the list shows Sora's title once made, else the first thing said", () {
    final l = SessionsRepository.summarize({
      'a': {
        'started': 1,
        'updated': 2,
        'device': 'HP',
        'title': 'Mencari Kafe',
        'turns': [
          {'role': 'user', 'text': 'cari kafe'},
        ],
      },
      'b': {
        'started': 1,
        'updated': 1,
        'device': 'HP',
        'turns': [
          {'role': 'user', 'text': 'halo sora'},
        ],
      },
    });
    expect(l.map((s) => s.title), ['Mencari Kafe', 'halo sora']);
  });
}
