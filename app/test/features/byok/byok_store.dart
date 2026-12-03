/// The Sorarin server's `/keys` endpoints, as the real one answers: the snapshot after every write, the secret never.
class ByokStore {
  final keys = <String, Map<String, Object?>>{
    'openai': {'provider': 'openai', 'nama': 'OpenAI', 'akhir': '9f3a', 'status': 'ok'},
  };
  final routes = <String, Map<String, Object?>>{};
  final modelsCalls = <String>[];
  final providers = <Map<String, Object?>>[
    {'id': 'openai', 'nama': 'OpenAI', 'kemampuan': ['chat', 'stt', 'tts']},
    {'id': 'anthropic', 'nama': 'Anthropic', 'kemampuan': ['chat']},
    {'id': 'groq', 'nama': 'Groq', 'kemampuan': ['chat', 'stt']},
  ];

  (int, Object?) handle(String method, String path, Object? body) {
    final map = body is Map ? body : const {};
    if (method == 'POST' && path == '/keys') {
      final key = '${map['key']}';
      if (key == 'bad') return (400, {'code': 'invalid_api_key', 'error': 'refused'});
      final id = '${map['provider']}';
      final name = providers.firstWhere((p) => p['id'] == id)['nama'];
      keys[id] = {
        'provider': id,
        'nama': name,
        'akhir': key.substring(key.length - 4),
        'status': 'ok',
      };
    } else if (method == 'DELETE' && path.startsWith('/keys/')) {
      keys.remove(path.split('/').last);
    } else if (method == 'PUT' && path == '/keys/routes') {
      final capability = '${map['kemampuan']}';
      if (map['provider'] == null) {
        routes.remove(capability);
      } else {
        routes[capability] = {'provider': map['provider'], 'model': map['model']};
      }
    } else if (path.endsWith('/models')) {
      modelsCalls.add(path);
      return (200, {
        'model': ['gpt-4o-mini', 'gpt-4.1'],
      });
    }
    return (200, {'kunci': keys.values.toList(), 'rute': routes, 'penyedia': providers});
  }
}
