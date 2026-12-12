// The pictures Sora drew, the decks and the Google files it made for the account (`/library`, account only), newest first a page at a time; each one is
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

  @override
  bool operator ==(Object other) => identical(this, other) || other is LibraryImage && id == other.id && created == other.created;

  @override
  int get hashCode => Object.hash(id, created);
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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryDeck &&
          id == other.id &&
          title == other.title &&
          url == other.url &&
          created == other.created &&
          slides.length == other.slides.length &&
          [for (var i = 0; i < slides.length; i++) slides[i] == other.slides[i]].every((e) => e);

  @override
  int get hashCode => Object.hash(id, title, url, created, Object.hashAll(slides));
}

/// One Google file Sora made for the account (specs/042-library-documents): a spreadsheet, document, deck or form.
class LibraryDocument {
  const LibraryDocument({required this.id, required this.tool, required this.name, required this.url, required this.created});
  final String id;

  /// `sheets`, `docs`, `slides` or `forms`: the viewer and the icon it opens with.
  final String tool;
  final String name;

  /// The file in Google.
  final String url;

  /// When Sora made it, Unix seconds.
  final int created;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryDocument &&
          id == other.id &&
          tool == other.tool &&
          name == other.name &&
          url == other.url &&
          created == other.created;

  @override
  int get hashCode => Object.hash(id, tool, name, url, created);
}

/// The chat tools that add a Google file to the Dokumen tab or take one off it.
const _documentTools = ['sheets_create', 'docs_create', 'slides_create', 'forms_create', 'drive_trash'];

class LibraryRepository {
  LibraryRepository(this._api);
  final ApiClient _api;

  /// The first page last read: the page's first frame, no spinner before the network answers.
  CursorPage<LibraryImage>? _first;
  List<LibraryImage>? get snapshot => _first?.items;
  CursorPage<LibraryImage>? get firstPage => _first;

  /// The first deck page last read, for the Presentasi tab's first frame.
  CursorPage<LibraryDeck>? _firstDecks;
  List<LibraryDeck>? get deckSnapshot => _firstDecks?.items;
  CursorPage<LibraryDeck>? get firstDeckPage => _firstDecks;

  /// The first documents page last read, for the Dokumen tab's first frame.
  CursorPage<LibraryDocument>? _firstDocuments;
  List<LibraryDocument>? get documentSnapshot => _firstDocuments?.items;
  CursorPage<LibraryDocument>? get firstDocumentPage => _firstDocuments;

  final _imageChanges = StreamController<void>.broadcast();
  final _documentChanges = StreamController<void>.broadcast();

  /// Emits when the first page of documents updates from the network.
  Stream<void> get documentChanges => _documentChanges.stream;
  final _deckChanges = StreamController<void>.broadcast();

  /// Emits when the first page of pictures updates from the network.
  Stream<void> get imageChanges => _imageChanges.stream;

  /// Emits when the first page of decks updates from the network.
  Stream<void> get deckChanges => _deckChanges.stream;

  /// Refreshes library pages after Sora finishes drawing an image or creating a presentation.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) {
    var pendingImages = false;
    var pendingDecks = false;
    var pendingDocuments = false;
    bool madeFile(String text) => _documentTools.any(text.contains);
    return events.listen((e) {
      if (e.kind == 'tool') {
        if (madeFile(e.text)) pendingDocuments = true;
        if (e.text.contains('buat_gambar')) pendingImages = true;
        if (e.text.contains('slides_create')) pendingDecks = true;
      } else if (e.kind == 'tool_result') {
        if (madeFile(e.text)) {
          pendingDocuments = false;
          unawaited(documents(force: true));
        }
        if (e.text.contains('buat_gambar')) {
          pendingImages = false;
          unawaited(page(force: true));
        }
        if (e.text.contains('slides_create')) {
          pendingDecks = false;
          unawaited(decks(force: true));
        }
      } else if (e.kind == 'changed' && e.text == 'library') {
        pendingImages = false;
        pendingDecks = false;
        pendingDocuments = false;
        unawaited(Future.wait([page(force: true), decks(force: true), documents(force: true)]));
      } else if (e.kind == 'done') {
        if (pendingDocuments) {
          pendingDocuments = false;
          unawaited(documents(force: true));
        }
        if (pendingImages) {
          pendingImages = false;
          unawaited(page(force: true));
        }
        if (pendingDecks) {
          pendingDecks = false;
          unawaited(decks(force: true));
        }
      }
    });
  }

  /// Warms the first pages at sign-in, quietly (the page opens with decks and pictures already).
  Future<void> prefetch() async {
    if (_first == null) await page();
    if (_firstDecks == null) await decks();
    if (_firstDocuments == null) await documents();
  }

  /// Signed out: the next account must not see this one's pictures or decks.
  void forget() {
    _first = null;
    _firstDecks = null;
    _firstDocuments = null;
  }

  /// One page, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryImage>?> page({String? cursor, int limit = 30, bool force = false}) async {
    final query = 'limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    if (cursor == null && (r.fromMemory || r.unchanged) && _first != null) return _first;
    final body = r.data as Map;
    final items = [
      for (final g in (body['items'] as List? ?? const []))
        if (g is Map) LibraryImage('${g['id']}', (g['created'] as num?)?.toInt() ?? 0),
    ];
    final result = CursorPage(items, next: body['next_cursor'] as String?);
    if (cursor == null) {
      _first = result;
      if (!r.fromCache) _imageChanges.add(null);
    }
    return result;
  }

  /// One page of decks, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryDeck>?> decks({String? cursor, int limit = 30, bool force = false}) async {
    final query = 'kind=presentation&limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    if (cursor == null && (r.fromMemory || r.unchanged) && _firstDecks != null) return _firstDecks;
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
    final result = CursorPage(items, next: body['next_cursor'] as String?);
    if (cursor == null) {
      _firstDecks = result;
      if (!r.fromCache) _deckChanges.add(null);
    }
    return result;
  }

  /// One page of the files Sora made, newest first; null when it could not be read (offline, refused).
  Future<CursorPage<LibraryDocument>?> documents({String? cursor, int limit = 30, bool force = false}) async {
    final query = 'kind=document&limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/library?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    if (cursor == null && (r.fromMemory || r.unchanged) && _firstDocuments != null) return _firstDocuments;
    final body = r.data as Map;
    final items = [
      for (final g in (body['items'] as List? ?? const []))
        if (g is Map && g['id'] is String && g['tool'] is String && g['url'] is String)
          LibraryDocument(
            id: g['id'] as String,
            tool: g['tool'] as String,
            name: '${g['name'] ?? ''}',
            url: g['url'] as String,
            created: (g['created'] as num?)?.toInt() ?? 0,
          ),
    ];
    final result = CursorPage(items, next: body['next_cursor'] as String?);
    if (cursor == null) {
      _firstDocuments = result;
      if (!r.fromCache) _documentChanges.add(null);
    }
    return result;
  }
}
