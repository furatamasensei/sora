import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/l10n/app_localizations.dart';
import 'package:sora/l10n/native_text.dart';

Future<AppLocalizations> l10n(String code) => AppLocalizations.delegate.load(Locale(code));

void main() {
  setUpAll(() async {
    // the app's Material delegate does this for the locale before any page builds
    await initializeDateFormatting();
  });

  test('Indonesian keeps the text it showed before the codes', () async {
    final id = await l10n('id');
    for (final (code, text) in [
      ('error.chatFailed', 'Maaf, Sora gagal menjawab. Coba kirim lagi.'),
      ('error.subscription', 'Langganan kamu belum aktif. Buka app Sorarin di HP untuk berlangganan.'),
      ('error.quota|', 'Kuota Sora bulan ini sudah habis.'),
      ('error.quota|2026-12-31', 'Kuota Sora bulan ini sudah habis. Terisi lagi tanggal 31 Desember.'),
      ('listen.idle|sora', '💤 Ucapkan "sora" lalu perintahmu'),
      ('listen.checking', '… memeriksa kata panggilan'),
      ('listen.awake', '🎙 Mendengarkan… bicara sekarang'),
      ('listen.busy|Mencari di web…', '⏳ Mencari di web…'),
      ('listen.busy|', '⏳ memproses…'),
      (r'cost|0.0123|203|3', r'Biaya sesi ini: $0.0123 (≈ Rp203) · Tavily 3 pencarian'),
      ('activity.web_search', 'Mencari di web…'),
      ('activity.working', 'Mengerjakan…'),
      ('activity.thinking', 'Berpikir…'),
      ('activity.hearing', 'mengenali suara…'),
      ('listen.busy|activity.web_search', '⏳ Mencari di web…'),
    ]) {
      expect(nativeText(id, code), text, reason: code);
    }
  });

  test('other languages read naturally and dates follow the locale', () async {
    expect(nativeText(await l10n('en'), 'error.quota|2026-12-31'),
        "You've used up this month's Sora quota. It refills on December 31.");
    expect(nativeText(await l10n('ja'), 'error.quota|2026-12-31'), '今月のSoraのクォータを使い切りました。12月31日に回復します。');
    expect(nativeText(await l10n('pt'), 'cost|0.0123|203|1'), r'Custo desta sessão: $0.0123 (≈ Rp203) · Tavily 1 pesquisa');
  });

  test('an argument that holds a pipe is kept whole in every language', () async {
    for (final code in ['en', 'id', 'ja', 'pt']) {
      final l = await l10n(code);
      expect(nativeText(l, 'listen.busy|a|b'), contains('a|b'), reason: code);
    }
  });

  test('activity codes read naturally and none is left untranslated', () async {
    expect(nativeText(await l10n('en'), 'activity.web_search'), 'Searching the web…');
    expect(nativeText(await l10n('ja'), 'activity.thinking'), '考えています…');
  });

  test('a date it cannot read still says the quota ran out', () async {
    final id = await l10n('id');
    expect(nativeText(id, 'error.quota|not-a-date'), 'Kuota Sora bulan ini sudah habis.');
    expect(nativeText(id, 'error.quota'), 'Kuota Sora bulan ini sudah habis.');
  });

  test('anything that is not a code shows unchanged', () async {
    final id = await l10n('id');
    for (final text in ['', 'halo', 'Sora bilang apa?', 'a|b', 'unknown.code|1', 'Maaf, Sora gagal menjawab.']) {
      expect(nativeText(id, text), text, reason: text);
    }
  });

  test('the date placeholder is a real date in every language', () async {
    for (final code in ['en', 'id', 'ja', 'pt']) {
      final l = await l10n(code);
      final text = nativeText(l, 'error.quota|2026-12-31');
      expect(text, isNot(contains('{date}')), reason: code);
      expect(text, contains(DateFormat.MMMMd(l.localeName).format(DateTime.utc(2026, 12, 31))), reason: code);
    }
  });

  test('integration phases name the tool or the file, and unknown ones fall back', () async {
    final id = await l10n('id');
    expect(nativeText(id, 'activity.integration.sheets.connecting'), 'Menghubungkan ke Google Sheets…');
    expect(nativeText(id, 'activity.integration.sheets.reading|Gaji Desember'), 'Membaca Gaji Desember…');
    expect(nativeText(id, 'activity.integration.docs.reading'), 'Membaca Google Docs…');
    expect(nativeText(id, 'activity.integration.sheets.working|Gaji'), 'Mengedit Gaji…');
    expect(nativeText(id, 'activity.integration.gmail.working'), 'Mengerjakan di Gmail…');
    expect(nativeText(id, 'activity.integration.sheets.finishing|Gaji'), 'Menyelesaikan…');
    expect(nativeText(id, 'activity.integration.sheets.dancing'), 'Mengerjakan…');
    expect(nativeText(id, 'activity.integration.fax.reading'), 'Mengerjakan…');
    final en = await l10n('en');
    expect(nativeText(en, 'activity.integration.sheets.reading|A|B'), 'Reading A…', reason: 'only the first argument is the file');
  });

  test('connector activity names the connector', () async {
    final id = await l10n('id');
    expect(nativeText(id, 'activity.connector.read|Google Drive'), 'Membaca Google Drive…');
    expect(nativeText(id, 'activity.connector.write|Google Drive'), 'Mengubah Google Drive…');
    final en = await l10n('en');
    expect(nativeText(en, 'activity.connector.read|Google Drive'), contains('Google Drive'));
    expect(nativeText(en, 'activity.connector.write|Google Drive'), contains('Google Drive'));
  });
}
