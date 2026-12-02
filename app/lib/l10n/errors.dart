import '../core/network/api_client.dart';
import 'app_localizations.dart';
import 'server_errors.dart';

/// The server's refusal for [r] in the user's language. Never the server's own English text.
String userError(AppLocalizations l10n, ApiResponse r) {
  final data = r.data;
  final code = data is Map ? (data['code'] ?? data['kode']) : null;
  if (code is String) {
    final text = serverErrorText(l10n, code);
    if (text != null) return text;
  }
  if (r.status == 0) return l10n.errorOffline;
  if (r.status >= 500) return l10n.errorServer;
  if (r.status == 401 || r.status == 403) return l10n.errorNotAllowed;
  if (r.status == 404) return l10n.errorNotFound;
  return l10n.errorRequest;
}
