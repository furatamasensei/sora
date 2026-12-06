// The pictures Sora drew for the account (`/library`, account only), newest first a page at a time; each one is
// read through `GET /attachments/{id}` by NotesRepository.image, which caches the bytes for this run.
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

class LibraryRepository {
  LibraryRepository(this._api);
  final ApiClient _api;

  /// The first page last read: the page's first frame, no spinner before the network answers.
  List<LibraryImage>? _first;
  List<LibraryImage>? get snapshot => _first;

  /// Warms the first page at sign-in, quietly (the page opens with pictures already).
  Future<void> prefetch() async {
    if (_first != null) return;
    final page = await this.page();
    if (page != null) _first = page.items;
  }

  /// Signed out: the next account must not see this one's pictures.
  void forget() => _first = null;

  /// One page, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryImage>?> page({String? cursor, int limit = 30}) async {
    final query = 'limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query');
    if (!r.ok || r.data is! Map) return null;
    final body = r.data as Map;
    final items = [
      for (final g in (body['items'] as List? ?? const []))
        if (g is Map) LibraryImage('${g['id']}', (g['created'] as num?)?.toInt() ?? 0),
    ];
    if (cursor == null) _first = items;
    return CursorPage(items, next: body['next_cursor'] as String?);
  }
}
