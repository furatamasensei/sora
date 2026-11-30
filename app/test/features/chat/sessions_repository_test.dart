import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';

void main() {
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
}
