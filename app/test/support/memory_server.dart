import 'package:sora/core/network/api_client.dart';

import 'fake_server.dart';

/// The Sorarin server's `/prefs`, `/memories` and `/settings`, merged like the real one: facts per id (null
/// forgets), settings per key.
class MemoryStore {
  final facts = <String, Object?>{
    'f1': {'text': 'namanya Donny', 'created': 2},
    'f2': {'text': 'suka kopi tanpa gula', 'created': 1},
  };
  final settings = <String, Object?>{'about': '', 'style': '', 'remember': true};
  final writes = <Map<String, Object?>>[];
  bool failWrites = false;

  (int, Object?) handle(String method, String path, Object? body) {
    switch (path) {
      case '/prefs':
        return (200, {
          'about': settings['about'],
          'style': settings['style'],
          'remember': settings['remember'] ?? true,
          'facts': facts,
        });
      case '/memories':
        if (method == 'PUT') {
          if (failWrites) return (500, {'error': 'server'});
          writes.add(body as Map<String, Object?>);
          for (final e in (body as Map).entries) {
            e.value == null ? facts.remove(e.key) : facts[e.key as String] = e.value;
          }
        }
        return (200, facts);
      case '/settings':
        if (method == 'PUT') {
          writes.add(body as Map<String, Object?>);
          settings.addAll(body);
        }
        return (200, settings);
    }
    return (404, {});
  }
}

ApiClient memoryApi(MemoryStore store) => apiOn(ScriptedServer(store.handle));
