// A tool's name, one-line description and what Sora can/never do, by its server id.
import '../../../l10n/l10n.dart';

extension IntegrationTexts on AppLocalizations {
  String toolName(String id) => switch (id) {
    'calendar' => integrationsToolCalendar,
    'sheets' => integrationsToolSheets,
    'docs' => integrationsToolDocs,
    'drive' => integrationsToolDrive,
    'gmail' => integrationsToolGmail,
    'forms' => integrationsToolForms,
    _ => id,
  };

  String toolDescription(String id) => switch (id) {
    'calendar' => integrationsCalendarDesc,
    'sheets' => integrationsSheetsDesc,
    'docs' => integrationsDocsDesc,
    'drive' => integrationsDriveDesc,
    'gmail' => integrationsGmailDesc,
    'forms' => integrationsFormsDesc,
    _ => '',
  };

  String toolCan(String id) => switch (id) {
    'calendar' => integrationsCalendarCan,
    'sheets' => integrationsSheetsCan,
    'docs' => integrationsDocsCan,
    'drive' => integrationsDriveCan,
    'gmail' => integrationsGmailCan,
    'forms' => integrationsFormsCan,
    _ => '',
  };

  String toolNever(String id) => switch (id) {
    'calendar' => integrationsCalendarNever,
    'sheets' => integrationsSheetsNever,
    'docs' => integrationsDocsNever,
    'drive' => integrationsDriveNever,
    'gmail' => integrationsGmailNever,
    'forms' => integrationsFormsNever,
    _ => '',
  };
}
