// The Integrasi marketplace: what the account installed, and the Google permission each tool asks for. The server
// keeps the (sealed) grant and every Google call; devices only install, uninstall and read the state.
import '../../../core/network/api_client.dart';
import '../../auth/data/google_auth.dart';
import '../../calendar/data/calendar_repository.dart' show calendarScope;

const driveFileScope = 'https://www.googleapis.com/auth/drive.file';
const spreadsheetsScope = 'https://www.googleapis.com/auth/spreadsheets';
const gmailSendScope = 'https://www.googleapis.com/auth/gmail.send';

/// Lists the whole Drive (names and links, never contents): restricted, so a public release needs Google's verification.
const driveMetadataScope = 'https://www.googleapis.com/auth/drive.metadata.readonly';

/// Asked beside the tool's scope: the server reads the Google account from the id_token they produce.
const identityScopes = ['openid', 'email'];

/// Each tool asks Google for its own permissions only (FR-003). Docs and Drive work on the app's own files with
/// drive.file, and Drive also lists the user's whole Drive; Sheets also edits the owner's existing spreadsheets (specs/012), and files new ones into the Sora
/// folder through Drive.
const integrationScopes = {
  'calendar': [calendarScope],
  'sheets': [spreadsheetsScope, driveFileScope],
  'docs': [driveFileScope],
  'drive': [driveFileScope, driveMetadataScope],
  'gmail': [gmailSendScope],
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
}

class IntegrationsRepository {
  IntegrationsRepository({required this._api, required this._google});

  final ApiClient _api;
  final GoogleAuth _google;

  /// All five tools, or null when the server could not be reached.
  Future<List<IntegrationTool>?> load() async {
    final r = await _api.get('/integrations');
    if (!r.ok || r.data is! Map) return null;
    final tools = (r.data as Map)['tools'];
    if (tools is! List) return null;
    return [for (final t in tools) if (t is Map<String, dynamic>) IntegrationTool.fromJson(t)];
  }

  /// Asks Google for [id]'s permission only, then installs it on the account. Null when the owner closed Google's
  /// screen (no error to show).
  Future<ApiResponse?> install(String id) async {
    final scopes = integrationScopes[id];
    if (scopes == null) return const ApiResponse(400, null);
    final code = await _google.serverAuthCode([...scopes, ...identityScopes]);
    if (code == null) return null;
    return _api.send('POST', '/integrations/$id/install', body: {'code': code});
  }

  Future<ApiResponse> uninstall(String id) => _api.send('DELETE', '/integrations/$id');

  /// Agenda events Sorarin holds that Google never got (0 when Calendar is not installed).
  Future<int> localOnly() async {
    final r = await _api.get('/integrations/calendar/sync-offer');
    return r.ok && r.data is Map ? (r.data as Map)['local_only'] as int? ?? 0 : 0;
  }

  /// The two-way sync: (sent, received), or null when it failed.
  Future<(int, int)?> syncAgenda() async {
    final r = await _api.send('POST', '/agenda/sync', receiveTimeout: const Duration(minutes: 2));
    if (!r.ok || r.data is! Map) return null;
    final d = r.data as Map;
    return (d['sent'] as int? ?? 0, d['received'] as int? ?? 0);
  }
}
