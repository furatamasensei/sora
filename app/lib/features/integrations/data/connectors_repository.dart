// The MCP connectors an account can connect (specs/029): catalog apps and the owner's own servers. The server keeps
// tokens, tools and every call; the app only lists them, connects, adds and disconnects.
import 'dart:async';

import '../../../core/network/api_client.dart';

/// Where one connector stands, as GET /connectors reports it.
enum ConnectorState { available, connected, reconnect, error }

/// One item of GET /connectors: a catalog app, or a custom server when [custom] is set.
class Connector {
  const Connector({
    required this.id,
    required this.name,
    required this.group,
    required this.icon,
    required this.custom,
    required this.state,
    required this.tools,
    this.url,
    this.account,
    this.connectedAt,
  });

  factory Connector.fromJson(Map<String, dynamic> j) => Connector(
    id: '${j['id']}',
    name: j['name'] as String? ?? '${j['id']}',
    group: j['group'] as String? ?? 'custom',
    icon: j['icon'] as String? ?? 'link',
    custom: j['custom'] == true,
    url: j['url'] as String?,
    account: j['account'] as String?,
    state: ConnectorState.values.firstWhere((s) => s.name == j['state'], orElse: () => ConnectorState.error),
    tools: (j['tools'] as num?)?.toInt() ?? 0,
    connectedAt: switch (j['connected_at']) {
      final num s => DateTime.fromMillisecondsSinceEpoch(s.toInt() * 1000),
      _ => null,
    },
  );

  final String id;
  final String name;

  /// productivity | creative | lifestyle | developer | custom.
  final String group;

  /// An asset key or an https URL.
  final String icon;
  final bool custom;
  final String? url;

  /// The label the server read from the remote (a workspace name), when connected.
  final String? account;
  final ConnectorState state;

  /// How many tools the connector offers; 0 when not connected.
  final int tools;
  final DateTime? connectedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Connector &&
          id == other.id &&
          name == other.name &&
          group == other.group &&
          icon == other.icon &&
          custom == other.custom &&
          url == other.url &&
          account == other.account &&
          state == other.state &&
          tools == other.tools &&
          connectedAt == other.connectedAt;

  @override
  int get hashCode => Object.hash(id, name, group, icon, custom, url, account, state, tools, connectedAt);
}

/// One tool of GET /connectors/{id}; read-only ones run without asking, the rest go through a plan.
class ConnectorAction {
  const ConnectorAction({required this.name, required this.description, required this.readOnly, this.title});

  factory ConnectorAction.fromJson(Map<String, dynamic> j) => ConnectorAction(
    name: '${j['name']}',
    title: j['title'] as String?,
    description: j['description'] as String? ?? '',
    readOnly: j['read_only'] == true,
  );

  final String name;
  final String? title;
  final String description;
  final bool readOnly;
}

class ConnectorDetail {
  const ConnectorDetail({required this.connector, this.actions = const []});

  final Connector connector;
  final List<ConnectorAction> actions;
}

/// What POST /connectors/{id}/connect answered: a browser page to open, or already connected.
sealed class ConnectResult {
  const ConnectResult();
}

/// The OAuth page to open; the app polls the list until the server reports the connection.
final class ConnectAuthorize extends ConnectResult {
  const ConnectAuthorize(this.url);
  final String url;
}

/// The server needed no auth: it is connected now.
final class ConnectDone extends ConnectResult {
  const ConnectDone();
}

/// A connector call the server refused; [code] is the contract's error code (e.g. 'private_address'), which the page
/// maps to plain text and never shows as is.
class ConnectorsException implements Exception {
  const ConnectorsException(this.code);
  final String code;

  @override
  String toString() => 'connectors refused ($code)';
}

/// The connectors routes of the contract; the cubit and the widget tests talk to this, never to the client.
abstract interface class ConnectorsSource {
  Future<List<Connector>> list();
  Future<ConnectorDetail> detail(String id);
  Future<ConnectResult> connect(String id);
  Future<Connector> addCustom(String url, {String? name});
  Future<void> disconnect(String id);
}

class ConnectorsRepository implements ConnectorsSource {
  ConnectorsRepository(this._api);
  final ApiClient _api;

  List<Connector>? _memory;
  final _details = <String, ConnectorDetail>{};
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever the connector list updates from a network fetch.
  Stream<void> get changes => _changes.stream;

  /// One connector's page as known now (prefetched, or its last load), for the page's first frame; null before any.
  ConnectorDetail? detailSnapshot(String id) => _details[id];

  /// The list known now (prefetched at sign-in, or the last load), for the page's first frame; null before any.
  List<Connector>? get snapshot => _memory;

  @override
  Future<List<Connector>> list({bool cachedOnly = false, bool force = false}) async {
    final r = await _api.get('/connectors', cachedOnly: cachedOnly, force: force);
    if ((r.fromMemory || r.unchanged) && _memory != null) return _memory!;
    _check(r);
    final rows = r.data is Map ? (r.data as Map)['connectors'] : null;
    if (rows is! List) throw const ConnectorsException('unreachable');
    final items = [
      for (final row in rows)
        if (row is Map<String, dynamic>) Connector.fromJson(row),
    ];
    if (!r.fromCache || _memory == null) {
      _memory = items;
      if (!cachedOnly && !r.fromCache) _changes.add(null);
    }
    return items;
  }

  /// Warms memory so the page opens with the list and no spinner: the disk cache at once, then the network.
  Future<void> prefetch() async {
    try {
      if (_memory == null) await list(cachedOnly: true);
    } on ConnectorsException {
      // no cached copy yet
    }
    try {
      await list();
    } on ConnectorsException {
      // offline: the page loads it again when it opens
    }
  }

  void forget() {
    _memory = null;
    _details.clear();
  }

  @override
  Future<ConnectorDetail> detail(String id, {bool cachedOnly = false, bool force = false}) async {
    final r = await _api.get('/connectors/${Uri.encodeComponent(id)}', cachedOnly: cachedOnly, force: force);
    if ((r.fromMemory || r.unchanged) && _details.containsKey(id)) return _details[id]!;
    _check(r);
    final data = r.data;
    if (data is! Map<String, dynamic>) throw const ConnectorsException('unreachable');
    final actions = data['actions'];
    final detail = ConnectorDetail(
      connector: Connector.fromJson(data),
      actions: [
        for (final a in actions is List ? actions : const [])
          if (a is Map<String, dynamic>) ConnectorAction.fromJson(a),
      ],
    );
    if (!r.fromCache || !_details.containsKey(id)) _details[id] = detail;
    return detail;
  }

  @override
  Future<ConnectResult> connect(String id) async {
    final r = await _api.send('POST', '/connectors/${Uri.encodeComponent(id)}/connect');
    _check(r);
    final data = r.data;
    if (data is Map && data['authorize_url'] is String) return ConnectAuthorize(data['authorize_url'] as String);
    if (data is Map && data['connected'] == true) return const ConnectDone();
    throw const ConnectorsException('unreachable');
  }

  @override
  Future<Connector> addCustom(String url, {String? name}) async {
    final r = await _api.send('POST', '/connectors/custom', body: {'url': url, 'name': ?name});
    _check(r);
    if (r.data is! Map<String, dynamic>) throw const ConnectorsException('unreachable');
    return Connector.fromJson(r.data! as Map<String, dynamic>);
  }

  @override
  Future<void> disconnect(String id) async {
    _check(await _api.send('DELETE', '/connectors/${Uri.encodeComponent(id)}'));
  }

  static void _check(ApiResponse r) {
    if (r.ok) return;
    final error = r.data is Map ? (r.data as Map)['error'] : null;
    throw ConnectorsException(error is String ? error : 'unreachable');
  }
}
