// The pictures Sora drew for the account (`/library`, account only), newest first a page at a time; each one is
// read through `GET /attachments/{id}` by NotesRepository.image, which caches the bytes for this run.
import 'dart:async';

import '../../../core/network/api_client.dart';
import '../../../core/paging.dart';

class LibraryImage {
  const LibraryImage(this.id, this.created);
  final String id;

  /// When it was drawn, Unix seconds.
  final int created;

  /// Its address in the app: `att:<id>`, the same shape a reply uses.
  String get src => 'att:$id';
}

/// One deck Sora composed: its file in Google Slides and its pages, stored as the account's pictures.
class LibraryDeck {
  const LibraryDeck({required this.id, required this.title, required this.url, required this.slides, required this.created});
  final String id;
  final String title;

  /// The file in Google Slides.
  final String url;

  /// Each page's attachment id, in page order.
  final List<String> slides;

  /// When it was made, Unix seconds.
  final int created;

  /// Its first page, as the grid draws it: `att:<id>`, the same shape a reply uses.
  String get cover => slides.isEmpty ? '' : 'att:${slides.first}';
  int get count => slides.length;
}

class LibraryRepository {
  LibraryRepository(this._api);
  final ApiClient _api;

  /// The first page last read: the page's first frame, no spinner before the network answers.
  List<LibraryImage>? _first;
  List<LibraryImage>? get snapshot => _first;

  /// The first deck page last read, for the Presentasi tab's first frame.
  List<LibraryDeck>? _firstDecks;
  List<LibraryDeck>? get deckSnapshot => _firstDecks;

  final _changes = StreamController<void>.broadcast();

  /// Emits whenever the first page of pictures or decks updates.
  Stream<void> get changes => _changes.stream;

  /// Refreshes library pages when Sora draws an image or creates a presentation.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where(
        (e) =>
            (e.kind == 'changed' && e.text == 'library') ||
            ((e.kind == 'tool' || e.kind == 'tool_result') &&
                (e.text.contains('buat_gambar') || e.text.contains('slides_create'))),
      )
      .listen((_) => unawaited(Future.wait([page(force: true), decks(force: true)])));

  /// Warms the first pages at sign-in, quietly (the page opens with decks and pictures already).
  Future<void> prefetch() async {
    if (_first == null) {
      final page = await this.page();
      if (page != null) _first = page.items;
    }
    if (_firstDecks == null) {
      final page = await decks();
      if (page != null) _firstDecks = page.items;
    }
  }

  /// Signed out: the next account must not see this one's pictures or decks.
  void forget() {
    _first = null;
    _firstDecks = null;
  }

  /// One page, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryImage>?> page({String? cursor, int limit = 30, bool force = false}) async {
    final query = 'limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    final body = r.data as Map;
    final items = [
      for (final g in (body['items'] as List? ?? const []))
        if (g is Map) LibraryImage('${g['id']}', (g['created'] as num?)?.toInt() ?? 0),
    ];
    if (cursor == null) {
      _first = items;
      if (!r.fromCache) _changes.add(null);
    }
    return CursorPage(items, next: body['next_cursor'] as String?);
  }

  /// One page of decks, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryDeck>?> decks({String? cursor, int limit = 30, bool force = false}) async {
    final query = 'kind=presentation&limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    final body = r.data as Map;
    final items = [
      for (final g in (body['items'] as List? ?? const []))
        if (g is Map)
          LibraryDeck(
            id: '${g['id']}',
            title: '${g['title'] ?? ''}',
            url: '${g['url'] ?? ''}',
            slides: [for (final s in (g['slides'] as List? ?? const [])) '$s'],
            created: (g['created'] as num?)?.toInt() ?? 0,
          ),
    ];
    if (cursor == null) {
      _firstDecks = items;
      if (!r.fromCache) _changes.add(null);
    }
    return CursorPage(items, next: body['next_cursor'] as String?);
  }
}
