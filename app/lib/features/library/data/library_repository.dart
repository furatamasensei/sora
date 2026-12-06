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

  /// One page, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryImage>?> page({String? cursor, int limit = 30}) async {
    final query = 'limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query');
    if (!r.ok || r.data is! Map) return null;
    final body = r.data as Map;
    return CursorPage(
      [
        for (final g in (body['items'] as List? ?? const []))
          if (g is Map) LibraryImage('${g['id']}', (g['created'] as num?)?.toInt() ?? 0),
      ],
      next: body['next_cursor'] as String?,
    );
  }
}
