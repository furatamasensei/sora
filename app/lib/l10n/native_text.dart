import 'package:intl/intl.dart';

import 'l10n.dart';

/// The Rust hub sends a stable code with `|`-separated arguments instead of display text (it does not know the
/// app's language), e.g. `listen.idle|sora` or `error.quota|2026-12-31`. This renders it in the current
/// language; anything that is not one of those codes comes back unchanged, so the user's own words still show.
String nativeText(AppLocalizations l10n, String codeOrText) {
  final p = codeOrText.split('|');
  String arg(int i) => i < p.length ? p[i] : '';
  // The last argument of a one-argument code is free text (an error) that may hold `|` itself: it takes the rest.
  String rest(int i) => i < p.length ? p.sublist(i).join('|') : '';
  if (p.first.startsWith('activity.integration.')) return _integrationPhase(l10n, p.first, arg(1));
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
    case 'error.daily':
      final date = DateTime.tryParse(arg(1));
      return date == null
          ? l10n.nativeErrorDaily
          : l10n.nativeErrorDailyRefill(DateFormat.MMMMd(l10n.localeName).format(date));
    case 'listen.idle':
      return l10n.desktopListenIdle(arg(1));
    case 'listen.checking':
      return l10n.desktopListenChecking;
    case 'listen.awake':
      return l10n.desktopListenAwake;
    case 'listen.busy':
      return l10n.desktopListenBusy(rest(1).isEmpty ? l10n.desktopWorking : nativeText(l10n, rest(1)));
    case 'cost':
      return l10n.desktopCost(arg(1), arg(2), int.tryParse(arg(3)) ?? 0);
    case 'activity.web_search':
      return l10n.nativeActivityWebSearch;
    case 'activity.place_search':
      return l10n.nativeActivityPlaceSearch;
    case 'activity.weather':
      return l10n.nativeActivityWeather;
    case 'activity.camera':
      return l10n.nativeActivityCamera;
    case 'activity.lists':
      return l10n.nativeActivityLists;
    case 'activity.calendar':
      return l10n.nativeActivityCalendar;
    case 'activity.notes':
      return l10n.nativeActivityNotes;
    case 'activity.finance':
      return l10n.nativeActivityFinance;
    case 'activity.debts':
      return l10n.nativeActivityDebts;
    case 'activity.open_laptop':
      return l10n.nativeActivityOpenLaptop;
    case 'activity.music':
      return l10n.nativeActivityMusic;
    case 'activity.read_page':
      return l10n.nativeActivityReadPage;
    case 'activity.click':
      return l10n.nativeActivityClick;
    case 'activity.type':
      return l10n.nativeActivityType;
    case 'activity.scroll':
      return l10n.nativeActivityScroll;
    case 'activity.back':
      return l10n.nativeActivityBack;
    case 'activity.working':
      return l10n.nativeActivityWorking;
    case 'activity.thinking':
      return l10n.nativeActivityThinking;
    case 'activity.hearing':
      return l10n.nativeActivityHearing;
    case 'activity.speaking':
      return l10n.nativeActivitySpeaking;
    case 'activity.loading_whisper':
      return l10n.nativeActivityLoadingWhisper;
    case 'activity.connector.read':
      return l10n.chatActivityConnectorRead(arg(1));
    case 'activity.connector.write':
      return l10n.chatActivityConnectorWrite(arg(1));
  }
  return codeOrText;
}

/// The display name of an integration id (`sheets`), or null for an unknown one.
String? integrationLabel(AppLocalizations l10n, String id) => switch (id) {
  'calendar' => l10n.integrationsToolCalendar,
  'sheets' => l10n.integrationsToolSheets,
  'docs' => l10n.integrationsToolDocs,
  'drive' => l10n.integrationsToolDrive,
  'gmail' => l10n.integrationsToolGmail,
  'forms' => l10n.integrationsToolForms,
  'slides' => l10n.integrationsToolSlides,
  _ => null,
};

/// `activity.integration.<tool>.<phase>` with an optional file name (specs/012 contracts/core-and-app.md).
String _integrationPhase(AppLocalizations l10n, String code, String file) {
  final parts = code.split('.');
  final tool = parts.length > 2 ? integrationLabel(l10n, parts[2]) : null;
  final phase = parts.length > 3 ? parts[3] : '';
  if (tool == null) return l10n.nativeActivityWorking;
  return switch (phase) {
    'connecting' => l10n.nativeIntegrationConnecting(tool),
    'reading' => file.isEmpty ? l10n.nativeIntegrationReading(tool) : l10n.nativeIntegrationReadingFile(file),
    'working' => file.isEmpty ? l10n.nativeIntegrationWorking(tool) : l10n.nativeIntegrationWorkingFile(file),
    'finishing' => l10n.nativeIntegrationFinishing,
    _ => l10n.nativeActivityWorking,
  };
}
