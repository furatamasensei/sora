// A tool's name, one-line description and what Sora can/never do, by its server id.
import '../../../l10n/l10n.dart';

extension IntegrationTexts on AppLocalizations {
  String toolName(String id) => switch (id) {
    'calendar' => integrationsToolCalendar,
    'sheets' => integrationsToolSheets,
    'docs' => integrationsToolDocs,
    'drive' => integrationsToolDrive,
    _ => integrationsToolGmail,
  };

  String toolDescription(String id) => switch (id) {
    'calendar' => integrationsCalendarDesc,
    'sheets' => integrationsSheetsDesc,
    'docs' => integrationsDocsDesc,
    'drive' => integrationsDriveDesc,
    _ => integrationsGmailDesc,
  };

  String toolCan(String id) => switch (id) {
    'calendar' => integrationsCalendarCan,
    'sheets' => integrationsSheetsCan,
    'docs' => integrationsDocsCan,
    'drive' => integrationsDriveCan,
    _ => integrationsGmailCan,
  };

  String toolNever(String id) => switch (id) {
    'calendar' => integrationsCalendarNever,
    'sheets' => integrationsSheetsNever,
    'docs' => integrationsDocsNever,
    'drive' => integrationsDriveNever,
    _ => integrationsGmailNever,
  };
}
