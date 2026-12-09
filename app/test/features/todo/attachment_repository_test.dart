import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

import '../../support/fake_server.dart';

/// `/attachments` as the server does it, on raw bytes.
class AttachmentServer implements HttpClientAdapter {
  final files = <String, (String, List<int>)>{};
  final seen = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    final bytes = body == null ? <int>[] : (await body.toList()).expand((b) => b).toList();
    seen.add('${o.method} ${o.path} ${o.headers['x-name'] ?? ''}');
    if (o.method == 'POST' && o.path == '/attachments') {
      files['f1'] = ('${o.headers['content-type']}', bytes);
      return ResponseBody.fromString(jsonEncode({'id': 'f1'}), 201, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    }
    final id = o.path.split('/').last;
    final f = files[id];
    if (f == null) return ResponseBody.fromString('{"error":"tidak ada"}', 404);
    if (o.method == 'DELETE') {
      files.remove(id);
      return ResponseBody.fromString('', 204);
    }
    return ResponseBody.fromBytes(Uint8List.fromList(f.$2), 200, headers: {
      Headers.contentTypeHeader: [f.$1],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('upload sends the raw bytes with type and URL-encoded name; download and delete', () async {
    final srv = AttachmentServer();
    final repo = TodoRepository(ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: srv));
    final a = await repo.uploadAttachment('struk toko.pdf', 'application/pdf', [37, 80, 68, 70]);
    expect(a, const TodoAttachment(id: 'f1', name: 'struk toko.pdf', mime: 'application/pdf'));
    expect(srv.files['f1']!.$1, startsWith('application/pdf'));
    expect(srv.files['f1']!.$2, [37, 80, 68, 70]);
    expect(srv.seen.first, 'POST /attachments struk%20toko.pdf');
    expect(await repo.downloadAttachment(a!), [37, 80, 68, 70]);
    await repo.deleteAttachment('f1');
    expect(srv.files, isEmpty);
    expect(await repo.downloadAttachment(a), isNull);
  });

  test('previews are fetched once per run; a failed fetch is tried again', () async {
    final srv = AttachmentServer();
    final repo = TodoRepository(ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: srv));
    const a = TodoAttachment(id: 'f1', name: 'x.png', mime: 'image/png');
    expect(await repo.preview(a), isNull, reason: 'not there yet');
    srv.files['f1'] = ('image/png', [1, 2, 3]);
    expect(await repo.preview(a), [1, 2, 3], reason: 'the failure was not kept');
    await repo.preview(a);
    expect(srv.seen.where((l) => l.startsWith('GET /attachments/f1')), hasLength(2));
  });

  test('previews evict oldest entry beyond 30-entry LRU cap', () async {
    final srv = AttachmentServer();
    for (var i = 0; i < 31; i++) {
      srv.files['f$i'] = ('image/png', [i]);
    }
    final repo = TodoRepository(ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: srv));
    for (var i = 0; i < 31; i++) {
      await repo.preview(TodoAttachment(id: 'f$i', name: 'x.png', mime: 'image/png'));
    }
    await repo.preview(const TodoAttachment(id: 'f0', name: 'x.png', mime: 'image/png'));
    expect(srv.seen.where((l) => l.startsWith('GET /attachments/f0')), hasLength(2));
  });
}
