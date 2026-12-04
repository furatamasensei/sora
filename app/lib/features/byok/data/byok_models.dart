// The BYOK page's data (specs/025-byok): the providers a key may come from, the saved keys (never the secret), and
// which provider and model serve each capability.
class ByokProvider {
  const ByokProvider({required this.id, required this.name, required this.capabilities});
  final String id;
  final String name;
  final List<String> capabilities;

  bool serves(String capability) => capabilities.contains(capability);

  static ByokProvider? fromJson(Object? data) {
    if (data is! Map) return null;
    final id = data['id'];
    if (id is! String) return null;
    final capabilities = data['kemampuan'];
    return ByokProvider(
      id: id,
      name: data['nama'] as String? ?? id,
      capabilities: capabilities is List ? [for (final c in capabilities) if (c is String) c] : const [],
    );
  }
}

/// One saved key: the provider it belongs to and its last four characters.
class ByokKey {
  const ByokKey({required this.provider, required this.name, required this.last4, required this.status});
  final String provider;
  final String name;
  final String last4;
  final String status;

  static ByokKey? fromJson(Object? data) {
    if (data is! Map) return null;
    final provider = data['provider'];
    if (provider is! String) return null;
    return ByokKey(
      provider: provider,
      name: data['nama'] as String? ?? provider,
      last4: data['akhir'] as String? ?? '',
      status: data['status'] as String? ?? '',
    );
  }
}

/// The provider and model a capability runs on; no route means Sora's own metered path.
class ByokRoute {
  const ByokRoute({required this.provider, required this.model});
  final String provider;
  final String model;

  static ByokRoute? fromJson(Object? data) {
    if (data is! Map || data['provider'] is! String) return null;
    return ByokRoute(provider: data['provider'] as String, model: data['model'] as String? ?? '');
  }
}

/// One read of `GET /keys`: what is saved, where each capability runs, and what may be picked.
class ByokSnapshot {
  const ByokSnapshot({required this.keys, required this.routes, required this.providers});
  final List<ByokKey> keys;
  final Map<String, ByokRoute> routes;
  final List<ByokProvider> providers;

  /// The capabilities a route may be set for.
  static const capabilities = ['chat', 'stt', 'tts'];

  ByokProvider? provider(String id) => providers.where((p) => p.id == id).firstOrNull;

  ByokKey? key(String provider) => keys.where((k) => k.provider == provider).firstOrNull;

  /// The providers with a saved key that can serve [capability].
  List<ByokProvider> forCapability(String capability) => [
    for (final p in providers)
      if (p.serves(capability) && key(p.id) != null) p,
  ];

  /// The account's chat runs on its own key: the server opens the paid features for it (specs/025-byok FR-009).
  bool get chatOnOwnKey => routes['chat'] != null;

  static ByokSnapshot? fromJson(Object? data) {
    if (data is! Map) return null;
    final keys = data['kunci'];
    final routes = data['rute'];
    final providers = data['penyedia'];
    return ByokSnapshot(
      keys: [if (keys is List) for (final k in keys) ?ByokKey.fromJson(k)],
      routes: _routes(routes),
      providers: [if (providers is List) for (final p in providers) ?ByokProvider.fromJson(p)],
    );
  }

  static Map<String, ByokRoute> _routes(Object? data) {
    final routes = <String, ByokRoute>{};
    if (data is Map) {
      for (final e in data.entries) {
        final route = ByokRoute.fromJson(e.value);
        if (route != null) routes['${e.key}'] = route;
      }
    }
    return routes;
  }
}
