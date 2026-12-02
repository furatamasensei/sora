import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/l10n/server_errors.dart';

void main() {
  // The server's list, copied so a code added there and not here shows up as a failure.
  final codes = RegExp(r'^\| `([a-z0-9_]+)`', multiLine: true)
      .allMatches(File('test/l10n/error_codes.md').readAsStringSync())
      .map((m) => m[1]!)
      .toList();

  test('error_codes.md holds the server codes', () {
    expect(codes, hasLength(greaterThan(50)));
  });

  for (final locale in const [
    Locale('en'),
    Locale('id'),
    Locale('ja'),
    Locale('pt'),
  ]) {
    test('every server error code has text in ${locale.languageCode}', () {
      final l10n = lookupAppLocalizations(locale);
      for (final code in codes) {
        expect(serverErrorText(l10n, code), isNotNull, reason: code);
      }
    });
  }

  test('marketplace codes and the old kode values have text', () {
    final l10n = lookupAppLocalizations(const Locale('id'));
    for (final code in [
      'integration_not_installed',
      'integration_needs_reconnect',
      'integration_scope_missing',
      'integration_file_unknown',
      'integration_not_configured',
      'integration_code_rejected',
      'integration_account_mismatch',
      'langganan',
      'kuota',
    ]) {
      expect(serverErrorText(l10n, code), isNotNull, reason: code);
    }
  });

  test('a code the server dropped has no text', () {
    final en = lookupAppLocalizations(const Locale('en'));
    for (final code in ['calendar_not_connected', 'calendar_connect_failed', 'calendar_consent_incomplete']) {
      expect(serverErrorText(en, code), isNull, reason: code);
    }
  });

  test('an unknown code has no text', () {
    expect(
      serverErrorText(lookupAppLocalizations(const Locale('en')), 'nope'),
      isNull,
    );
  });
}
