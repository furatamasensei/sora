// The Integrasi marketplace: what the account installed, and the Google permission each tool asks for. The server
// keeps the (sealed) grant and every Google call; devices only install, uninstall and read the state.
import 'dart:async';

import '../../../core/network/api_client.dart';
import '../../auth/data/google_auth.dart';
import '../../calendar/data/calendar_repository.dart' show calendarScope;

const driveFileScope = 'https://www.googleapis.com/auth/drive.file';
const spreadsheetsScope = 'https://www.googleapis.com/auth/spreadsheets';
const gmailSendScope = 'https://www.googleapis.com/auth/gmail.send';

/// Asked beside the tool's scope: the server reads the Google account from the id_token they produce.
const identityScopes = ['openid', 'email'];

/// Each tool asks Google for its own permissions only (FR-003), never a restricted one (specs/028): Docs, Drive and
/// Forms work with drive.file on the files Sora made or the owner picked; Sheets also edits the owner's existing
/// spreadsheets (specs/012), and files new ones into the Sora folder through Drive.
const integrationScopes = {
  'calendar': [calendarScope],
  'sheets': [spreadsheetsScope, driveFileScope],
  'docs': [driveFileScope],
  'drive': [driveFileScope],
  'gmail': [gmailSendScope],
  'forms': [driveFileScope],
  'slides': [driveFileScope],
};

enum IntegrationHealth { ok, reconnect }

/// One tool as the server reports it; [id] is one of [integrationScopes]' keys.
class IntegrationTool {
  const IntegrationTool({required this.id, required this.installed, this.health = IntegrationHealth.ok, this.account, this.installedAt});

  factory IntegrationTool.fromJson(Map<String, dynamic> json) => IntegrationTool(
    id: '${json['id']}',
    installed: json['installed'] == true,
    health: json['health'] == 'reconnect' ? IntegrationHealth.reconnect : IntegrationHealth.ok,
    account: json['account'] as String?,
    installedAt: (json['installed_at'] as num?)?.toInt(),
  );

  final String id;
  final bool installed;
  final IntegrationHealth health;

  /// The Google account the grant belongs to; null when nothing is installed.
  final String? account;
  final int? installedAt;

  bool get needsReconnect => installed && health == IntegrationHealth.reconnect;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IntegrationTool &&
          id == other.id &&
          installed == other.installed &&
          health == other.health &&
          account == other.account &&
          installedAt == other.installedAt;

  @override
  int get hashCode => Object.hash(id, installed, health, account, installedAt);
}

class IntegrationsRepository {
  IntegrationsRepository({required this._api, required this._google});

  final ApiClient _api;
  final GoogleAuth _google;

  List<IntegrationTool>? _memory;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever the installed tool list updates.
  Stream<void> get changes => _changes.stream;

  /// The tools known now (prefetched at sign-in, or the last load), for the page's first frame; null before any.
  List<IntegrationTool>? get snapshot => _memory;

  /// All five tools, or null when the server could not be reached (the cached copy when offline).
  Future<List<IntegrationTool>?> load({bool cachedOnly = false, bool force = false}) async {
    final r = await _api.get('/integrations', cachedOnly: cachedOnly, force: force);
    if ((r.fromMemory || r.unchanged) && _memory != null) return _memory;
    final tools = r.ok ? _parse(r.data) : null;
    if (tools != null && (!r.fromCache || _memory == null)) {
      _memory = tools;
      if (!cachedOnly && !r.fromCache) _changes.add(null);
    }
    return tools;
  }

  /// Warms memory so the page opens with the tools and no loading: the disk cache at once, then the network.
  Future<void> prefetch() async {
    if (_memory == null) await load(cachedOnly: true);
    await load();
  }

  void forget() => _memory = null;

  static List<IntegrationTool>? _parse(Object? data) {
    final tools = data is Map ? data['tools'] : null;
    if (tools is! List) return null;
    return [for (final t in tools) if (t is Map<String, dynamic>) IntegrationTool.fromJson(t)];
  }

  /// Asks Google for [id]'s permission, then installs it on the account. Null when the owner closed Google's
  /// screen (no error to show). The tools already installed are asked again with it: the new refresh token
  /// replaces the old one and holds only what this consent grants, so leaving them out cut their access.
  Future<ApiResponse?> install(String id) async {
    final scopes = integrationScopes[id];
    if (scopes == null) return const ApiResponse(400, null);
    final kept = [
      for (final t in _memory ?? const <IntegrationTool>[])
        if (t.installed && t.id != id) ...?integrationScopes[t.id],
    ];
    final code = await _google.serverAuthCode({...scopes, ...kept, ...identityScopes}.toList());
    if (code == null) return null;
    final r = await _api.send('POST', '/integrations/$id/install', body: {'code': code});
    if (r.ok) _api.invalidate('/calendar/status');
    return r;
  }

  /// Sign-in's consent: Google's screen lists every permission Sora uses, and the tools whose permission the owner
  /// allows are installed at once. An account that already has a tool is not asked again: it made its choice, and
  /// asking would bring back the tools it removed.
  Future<void> consentAtSignIn() async {
    final tools = await load(force: true);
    if (tools == null || tools.any((t) => t.installed)) return;
    final scopes = {for (final s in integrationScopes.values) ...s, ...identityScopes}.toList();
    final code = await _google.serverAuthCode(scopes, signedIn: true);
    if (code == null) return;
    final r = await _api.send('POST', '/integrations/install', body: {'code': code});
    if (!r.ok) return;
    _api.invalidate('/calendar/status');
    await load(force: true);
  }

  Future<ApiResponse> uninstall(String id) async {
    final r = await _api.send('DELETE', '/integrations/$id');
    if (r.ok) _api.invalidate('/calendar/status');
    return r;
  }

  /// A five-minute link to Google's picker, where the owner picks their own Drive files for Sora; the refusal
  /// (nothing installed) as the response.
  Future<(String?, ApiResponse)> pickerUrl() async {
    final r = await _api.send('POST', '/integrations/picker');
    final url = r.ok && r.data is Map ? (r.data as Map)['url'] as String? : null;
    return (url, r);
  }

  /// Agenda events Sorarin holds that Google never got (0 when Calendar is not installed).
  Future<int> localOnly() async {
    final r = await _api.get('/integrations/calendar/sync-offer');
    return r.ok && r.data is Map ? (r.data as Map)['local_only'] as int? ?? 0 : 0;
  }

  /// The two-way sync: (sent, received), or null when it failed.
  Future<(int, int)?> syncAgenda() async {
    final r = await _api.send('POST', '/agenda/sync', receiveTimeout: const Duration(minutes: 2));
    if (!r.ok || r.data is! Map) return null;
    _api.invalidate('/notes');
    final d = r.data as Map;
    return (d['sent'] as int? ?? 0, d['received'] as int? ?? 0);
  }
}
