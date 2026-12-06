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
    'slides' => integrationsToolSlides,
    _ => id,
  };

  String toolDescription(String id) => switch (id) {
    'calendar' => integrationsCalendarDesc,
    'sheets' => integrationsSheetsDesc,
    'docs' => integrationsDocsDesc,
    'drive' => integrationsDriveDesc,
    'gmail' => integrationsGmailDesc,
    'forms' => integrationsFormsDesc,
    'slides' => integrationsSlidesDesc,
    _ => '',
  };

  String toolCan(String id) => switch (id) {
    'calendar' => integrationsCalendarCan,
    'sheets' => integrationsSheetsCan,
    'docs' => integrationsDocsCan,
    'drive' => integrationsDriveCan,
    'gmail' => integrationsGmailCan,
    'forms' => integrationsFormsCan,
    'slides' => integrationsSlidesCan,
    _ => '',
  };

  String toolNever(String id) => switch (id) {
    'calendar' => integrationsCalendarNever,
    'sheets' => integrationsSheetsNever,
    'docs' => integrationsDocsNever,
    'drive' => integrationsDriveNever,
    'gmail' => integrationsGmailNever,
    'forms' => integrationsFormsNever,
    'slides' => integrationsSlidesNever,
    _ => '',
  };

  /// A plugin's paragraph and three example requests (Google tools and catalog apps); null for a custom server.
  (String, List<String>)? pluginAbout(String id) {
    final (story, asks) = switch (id) {
      'calendar' => (pluginStoryCalendar, pluginAskCalendar),
      'sheets' => (pluginStorySheets, pluginAskSheets),
      'docs' => (pluginStoryDocs, pluginAskDocs),
      'drive' => (pluginStoryDrive, pluginAskDrive),
      'gmail' => (pluginStoryGmail, pluginAskGmail),
      'forms' => (pluginStoryForms, pluginAskForms),
      'slides' => (pluginStorySlides, pluginAskSlides),
      'notion' => (pluginStoryNotion, pluginAskNotion),
      'linear' => (pluginStoryLinear, pluginAskLinear),
      'monday' => (pluginStoryMonday, pluginAskMonday),
      'figma' => (pluginStoryFigma, pluginAskFigma),
      'canva' => (pluginStoryCanva, pluginAskCanva),
      'vercel' => (pluginStoryVercel, pluginAskVercel),
      'stripe' => (pluginStoryStripe, pluginAskStripe),
      'hex' => (pluginStoryHex, pluginAskHex),
      'amplitude' => (pluginStoryAmplitude, pluginAskAmplitude),
      _ => ('', ''),
    };
    return story.isEmpty ? null : (story, asks.split('\n'));
  }
}
