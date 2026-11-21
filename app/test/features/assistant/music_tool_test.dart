import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/assistant/phone_tools/tools/music_tools.dart';

Map<String, dynamic> song(String id, String plays, [String title = 'Negoro Angin']) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': id},
    'flexColumns': [
      for (final t in [title, 'Artist • $title • 5:13', plays])
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {'text': t},
              ],
            },
          },
        },
    ],
  },
};

Map<String, dynamic> response(List<Map<String, dynamic>> songs) => {
  'contents': {
    'tabbedSearchResultsRenderer': {
      'tabs': [
        {
          'tabRenderer': {
            'content': {
              'sectionListRenderer': {
                'contents': [
                  {'itemSectionRenderer': {}},
                  {
                    'musicShelfRenderer': {'contents': songs},
                  },
                ],
              },
            },
          },
        },
      ],
    },
  },
};

void main() {
  test('mostPlayedSongId picks the song with the most plays', () {
    final resp = response([
      song('IMg-w8g8Ekk', '18M plays'),
      song('BLQPNaBklGA', '133M plays'),
      song('VVpL8g1oFr4', '47M plays'),
      song('JalsMKSjlyQ', '363 plays'),
      song('m8XkTEXQT7c', '18K plays'),
    ]);
    expect(mostPlayedSongId(resp, 'negoro angin'), 'BLQPNaBklGA');
  });

  test('play counts with decimals and B compare correctly', () {
    expect(mostPlayedSongId(response([song('a', '4.2M plays'), song('b', '1.1B plays')]), 'negoro angin'), 'b');
  });

  test('without play counts, the first song wins', () {
    expect(mostPlayedSongId(response([song('a', ''), song('b', '')]), 'negoro angin'), 'a');
  });

  test('mostPlayedSongId is null for an empty or unexpected response', () {
    expect(mostPlayedSongId({}, 'x'), isNull);
    expect(mostPlayedSongId({'contents': 'x'}, 'x'), isNull);
  });

  // Logged 2026-11-21: query "Negoro Angin Denny Chaknan" played Kartonyono Medot Janji (358M).
  test('a more-played song with a different title does not win', () {
    final resp = response([
      song('BLQPNaBklGA', '133M plays'),
      song('cundamani', '93M plays', 'Cundamani'),
      song('kartonyono', '358M plays', 'Kartonyono Medot Janji'),
      song('IMg-w8g8Ekk', '18M plays'),
    ]);
    expect(mostPlayedSongId(resp, 'Negoro Angin Denny Chaknan'), 'BLQPNaBklGA');
    expect(mostPlayedSongId(resp, 'lagu negoro angin'), 'BLQPNaBklGA');
  });

  test('feat. and brackets in the title are ignored when matching', () {
    final resp = response([song('x', '1M plays', 'Other'), song('kyoto', '213M plays', 'Kyoto (feat. Sirah)')]);
    expect(mostPlayedSongId(resp, 'kyoto skrillex'), 'kyoto');
  });

  test('no title in the query: YouTube Music\'s first result', () {
    final resp = response([song('adoh', '4.1M plays', 'Adoh'), song('kartonyono', '358M plays', 'Kartonyono Medot Janji')]);
    expect(mostPlayedSongId(resp, 'denny caknan'), 'adoh');
  });
}
