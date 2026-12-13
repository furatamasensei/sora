import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../phone_tool.dart';

/// The song to play from a YouTube Music (InnerTube) search response, or null: the most-played one whose title is in
/// `query` (so "negoro angin" picks the original over covers, not another hit by the same artist); if no title
/// matches, YouTube Music's first result.
String? mostPlayedSongId(Map<String, dynamic> resp, String query) {
  String? first, best;
  var bestPlays = -1.0;
  final asked = _words(query);
  String col(List cols, int i) =>
      ((cols[i]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?) ?? const []).map((x) => x['text']).join();
  try {
    final sections = resp['contents']['tabbedSearchResultsRenderer']['tabs'][0]['tabRenderer']['content']['sectionListRenderer']['contents'] as List;
    for (final s in sections) {
      for (final item in (s['musicShelfRenderer']?['contents'] as List?) ?? const []) {
        final r = item['musicResponsiveListItemRenderer'];
        final id = r?['playlistItemData']?['videoId'];
        if (id is! String) continue;
        first ??= id;
        final cols = (r['flexColumns'] as List?) ?? const [];
        if (cols.isEmpty) continue;
        final title = _words(col(cols, 0).replaceAll(RegExp(r'[(\[].*?[)\]]'), ''));
        if (title.isEmpty || !asked.containsAll(title)) continue;
        final plays = _plays(col(cols, cols.length - 1));
        if (plays > bestPlays) (best, bestPlays) = (id, plays);
      }
    }
  } catch (_) {}
  return best ?? first;
}

Set<String> _words(String s) => s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toSet();

/// "133M plays" → 133e6; 0 when there is no count (English UI, `hl: en`).
double _plays(String s) {
  final m = RegExp(r'([\d.]+)\s*([KMB]?)\s+plays').firstMatch(s);
  if (m == null) return 0;
  return double.parse(m[1]!) * const {'': 1, 'K': 1e3, 'M': 1e6, 'B': 1e9}[m[2]]!;
}

/// Looks a song up on YouTube Music's web API (unofficial, no key).
class SongSearch {
  SongSearch(this._dio);
  final Dio _dio;

  /// The video id to play, or null on any failure.
  Future<String?> find(String query) async {
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
        data: {
          'context': {
            'client': {'clientName': 'WEB_REMIX', 'clientVersion': '1.20241127.01.00', 'hl': 'en', 'gl': 'ID'},
          },
          'query': query,
          'params': 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D', // "Songs" filter
        },
        options: Options(headers: {'Origin': 'https://music.youtube.com'}, sendTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)),
      );
      return r.statusCode == 200 && r.data != null ? mostPlayedSongId(r.data!, query) : null;
    } on DioException {
      return null;
    }
  }
}

class PlayMusicTool extends PhoneTool {
  const PlayMusicTool(this._search);
  final SongSearch _search;

  @override
  String get name => 'play_music';
  @override
  String get description => 'Search and play music on the phone (YouTube Music).';
  @override
  Map<String, dynamic> get properties => {'query': stringParam('Song, album or artist title.')};
  @override
  List<String> get required => const ['query'];
  // opens YouTube Music: overlay is needed only when Sora cannot stand in front of it (research.md R3)
  @override
  List<String> get permissions =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ? const [] : const ['Tampil di atas app lain'];

  @override
  Future<String> run(ToolArgs a) async {
    final q = a.text('query');
    final id = await _search.find(q);
    final uri = Uri.parse(id != null ? 'https://music.youtube.com/watch?v=$id' : 'https://music.youtube.com/search?q=${Uri.encodeQueryComponent(q)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) throw 'could not open YouTube Music'; // l10n-ignore: tool spec or result for the model
    return id != null ? 'Playing "$q" on YouTube Music.' : 'No automatic match for the song; YouTube Music opened with the search "$q".'; // l10n-ignore: tool spec or result for the model
  }
}

/// Media keys reach whatever app is playing.
class MusicControlTool extends PhoneTool {
  const MusicControlTool();
  static const _channel = MethodChannel('sora/media');

  @override
  String get name => 'music_control';
  @override
  String get description => 'Control the music playing on the phone.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {
    'action': {
      'type': 'string',
      'enum': ['play', 'pause', 'next', 'previous'],
    },
  };
  @override
  List<String> get required => const ['action'];

  @override
  Future<String> run(ToolArgs a) async {
    // the phone's channel takes the stored key names
    const keys = {'play': 'putar', 'pause': 'jeda', 'next': 'berikutnya', 'previous': 'sebelumnya'};
    await _channel.invokeMethod('key', {'aksi': keys[a.text('action')]});
    return 'Music: ${a.text('action')}.';
  }
}
