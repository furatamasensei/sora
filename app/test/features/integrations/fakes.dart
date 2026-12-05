import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/integrations/data/connectors_repository.dart';

/// A connector the test says the server has; available unless [state] says otherwise.
Connector connector(
  String id, {
  String? name,
  String group = 'productivity',
  String icon = 'link',
  bool custom = false,
  String? url,
  String? account,
  ConnectorState state = ConnectorState.available,
  int tools = 0,
  DateTime? connectedAt,
}) => Connector(
  id: id,
  name: name ?? id,
  group: group,
  icon: icon,
  custom: custom,
  url: url,
  account: account,
  state: state,
  tools: tools,
  connectedAt: state == ConnectorState.available ? null : connectedAt,
);

/// The connectors routes without a server: [items] and [details] say what exists, the error fields refuse a call with
/// that contract code, and every call is recorded in [calls]. A pending connect's polls read [script]: each [list]
/// takes the next entry and the last one repeats, so a test can answer available once then connected.
class FakeConnectorsSource implements ConnectorsSource {
  List<Connector> items = [];
  final List<List<Connector>> script = [];
  final Map<String, ConnectorDetail> details = {};
  final calls = <String>[];

  ConnectResult connectResult = const ConnectDone();
  Connector? addResult;
  String? listError, detailError, connectError, addError, disconnectError;
  int listCalls = 0;

  void _refuse(String? code) {
    if (code != null) throw ConnectorsException(code);
  }

  @override
  Future<List<Connector>> list() async {
    calls.add('list');
    listCalls++;
    _refuse(listError);
    if (script.isNotEmpty) items = script.length > 1 ? script.removeAt(0) : script.first;
    return items;
  }

  @override
  Future<ConnectorDetail> detail(String id) async {
    calls.add('detail $id');
    _refuse(detailError);
    final known = details[id];
    if (known != null) return known;
    final item = items.where((c) => c.id == id).firstOrNull;
    if (item == null) throw const ConnectorsException('not_found');
    return ConnectorDetail(connector: item);
  }

  @override
  Future<ConnectResult> connect(String id) async {
    calls.add('connect $id');
    _refuse(connectError);
    if (connectResult is ConnectDone) {
      items = [for (final c in items) c.id == id ? _state(c, ConnectorState.connected) : c];
    }
    return connectResult;
  }

  @override
  Future<Connector> addCustom(String url, {String? name}) async {
    calls.add('addCustom $url');
    _refuse(addError);
    final added =
        addResult ?? connector('custom_ab12', name: name ?? url, group: 'custom', icon: 'link', custom: true, url: url);
    items = [...items, added];
    return added;
  }

  @override
  Future<void> disconnect(String id) async {
    calls.add('disconnect $id');
    _refuse(disconnectError);
    // DELETE removes a custom server's entry; a built-in one stays listed as available.
    items = [
      for (final c in items)
        if (c.id != id) c else if (!c.custom) _state(c, ConnectorState.available),
    ];
  }

  static Connector _state(Connector c, ConnectorState state) => Connector(
    id: c.id,
    name: c.name,
    group: c.group,
    icon: c.icon,
    custom: c.custom,
    url: c.url,
    account: c.account,
    state: state,
    tools: c.tools,
    connectedAt: c.connectedAt,
  );
}

/// The name the task list uses for the same fake, so either reads right in a widget test.
typedef FakeConnectorsRepository = FakeConnectorsSource;

/// The plugins page's list (its search field has a scrollable of its own), for `scrollUntilVisible`.
Finder get pluginsList => find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
