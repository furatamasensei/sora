import 'package:intl/intl.dart';

import 'l10n.dart';

/// The Rust hub sends a stable code with `|`-separated arguments instead of display text (it does not know the
/// app's language), e.g. `presence.near|-70` or `error.quota|2026-12-31`. This renders it in the current
/// language; anything that is not one of those codes comes back unchanged, so the user's own words still show.
String nativeText(AppLocalizations l10n, String codeOrText) {
  final p = codeOrText.split('|');
  String arg(int i) => i < p.length ? p[i] : '';
  switch (p.first) {
    case 'error.chatFailed':
      return l10n.nativeErrorChatFailed;
    case 'error.subscription':
      return l10n.nativeErrorSubscription;
    case 'error.quota':
      final date = DateTime.tryParse(arg(1));
      return date == null
          ? l10n.nativeErrorQuota
          : l10n.nativeErrorQuotaRefill(DateFormat.MMMMd(l10n.localeName).format(date));
    case 'link.off':
      return l10n.desktopLinkOff;
    case 'link.wait':
      return l10n.desktopLinkWait;
    case 'link.online':
      return l10n.desktopLinkOnline(arg(1));
    case 'link.onlineWifi':
      return l10n.desktopLinkOnlineWifi(arg(1));
    case 'presence.near':
      return l10n.desktopPresenceNear(arg(1));
    case 'presence.away':
      return l10n.desktopPresenceAway;
    case 'presence.scanning':
      return l10n.desktopPresenceScanning;
    case 'presence.error':
      return l10n.desktopPresenceError(arg(1));
    case 'presence.hint':
      return l10n.desktopPresenceHint(arg(1));
    case 'info.ok':
      return l10n.desktopInfo(arg(1), arg(2), arg(3), arg(4), arg(5));
    case 'info.hint':
      return l10n.desktopInfoHint(arg(1), arg(2));
    case 'listen.idle':
      return l10n.desktopListenIdle(arg(1));
    case 'listen.checking':
      return l10n.desktopListenChecking;
    case 'listen.awake':
      return l10n.desktopListenAwake;
    case 'listen.busy':
      return l10n.desktopListenBusy(arg(1).isEmpty ? l10n.desktopWorking : arg(1));
    case 'cost':
      return l10n.desktopCost(arg(1), arg(2), int.tryParse(arg(3)) ?? 0);
    case 'wifi.off':
      return l10n.desktopWifiOff;
    case 'wifi.connecting':
      return l10n.desktopWifiConnecting;
    case 'wifi.ok':
      return l10n.desktopWifiOk(arg(1), arg(2), arg(3));
    case 'wifi.failed':
      return l10n.desktopWifiFailed(arg(1));
  }
  return codeOrText;
}
