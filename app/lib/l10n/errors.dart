import '../core/network/api_client.dart';
import 'app_localizations.dart';

/// The server's refusal for [r] in the user's language. Never the server's own English text.
String userError(AppLocalizations l10n, ApiResponse r) {
  final data = r.data;
  final code = data is Map ? (data['code'] ?? data['kode']) as Object? : null;
  switch (code) {
    case 'subscription_inactive':
    case 'langganan':
      return l10n.errorSubscriptionInactive;
    case 'quota_exceeded':
    case 'kuota':
      return l10n.errorQuotaExceeded;
  }
  if (r.status == 0) return l10n.errorOffline;
  if (r.status >= 500) return l10n.errorServer;
  if (r.status == 401 || r.status == 403) return l10n.errorNotAllowed;
  if (r.status == 404) return l10n.errorNotFound;
  return l10n.errorRequest;
}
