# Quickstart: Developer tools switch

1. Run the app with a fresh device preference.
2. Open Settings: no Advanced section, no engine extras, no AI hint.
3. Turn on Developer tools at the bottom: the sections appear.
4. Kill and reopen the app: the switch is still on.
5. Turn it off: the sections disappear; wake word, owner voice, language and theme remain.

Automated check: `flutter test test/features/settings/settings_page_test.dart`.
