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
      ('link.off', 'tidak terhubung'),
      ('link.wait', 'port terbuka, firmware belum menjawab'),
      ('link.online|12', 'online · ping 12 ms'),
      ('link.onlineWifi|12', 'online · ping 12 ms (WiFi)'),
      ('presence.near|-70', '📶 kacamata dekat (-70 dBm)'),
      ('presence.away', '🚶 di luar jangkauan: kacamata Sora mandiri'),
      ('presence.scanning', 'Bluetooth: memindai…'),
      ('presence.error|adapter mati', 'Bluetooth: adapter mati'),
      (
        'presence.hint|-70',
        'Patokan: sinyal Bluetooth kacamata ≥ -70 dBm (PRESENCE_RSSI di .env) dan terdengar dalam 8 detik terakhir.',
      ),
      (
        'info.ok|32 °C|1j 2m 3d|120|100|2.5',
        '32 °C · 1j 2m 3d · RAM bebas 120 KB (min 100 KB) · PSRAM 2.5 MB',
      ),
      ('info.ok|-|0j 0m 5d|120|100|2.5', '- · 0j 0m 5d · RAM bebas 120 KB (min 100 KB) · PSRAM 2.5 MB'),
      ('info.hint|1.2.3|BROWN_OUT', '1.2.3 · reset terakhir: BROWN_OUT'),
      ('listen.idle|sora', '💤 Ucapkan "sora" lalu perintahmu'),
      ('listen.checking', '… memeriksa kata panggilan'),
      ('listen.awake', '🎙 Mendengarkan… bicara sekarang'),
      ('listen.busy|Mencari di web…', '⏳ Mencari di web…'),
      ('listen.busy|', '⏳ memproses…'),
      (r'cost|0.0123|203|3', r'Biaya sesi ini: $0.0123 (≈ Rp203) · Tavily 3 pencarian'),
      ('wifi.off', 'tidak terhubung'),
      ('wifi.connecting', 'menghubungkan…'),
      ('wifi.ok|192.168.1.7|192.168.1.1|-60', 'terhubung · IP 192.168.1.7 · gateway 192.168.1.1 · -60 dBm'),
      ('wifi.failed|salah sandi', 'gagal — salah sandi'),
      ('wifi.failed|a|b', 'gagal — a|b'),
      ('activity.web_search', 'Mencari di web…'),
      ('activity.working', 'Mengerjakan…'),
      ('activity.thinking', 'Berpikir…'),
      ('activity.hearing', 'mengenali suara…'),
      ('listen.busy|activity.web_search', '⏳ Mencari di web…'),
      ('notice.unpaired', 'Kacamata belum dipasangkan. Pasangkan lewat menu Kacamata (HP atau komputer).'),
      ('notice.board_error|frame rusak | lagi', 'frame rusak | lagi'),
    ]) {
      expect(nativeText(id, code), text, reason: code);
    }
  });

  test('other languages read naturally and dates follow the locale', () async {
    expect(nativeText(await l10n('en'), 'error.quota|2026-12-31'),
        "You've used up this month's Sora quota. It refills on December 31.");
    expect(nativeText(await l10n('ja'), 'error.quota|2026-12-31'), '今月のSoraのクォータを使い切りました。12月31日に回復します。');
    expect(nativeText(await l10n('pt'), 'presence.away'), '🚶 fora de alcance: os óculos Sora funcionam sozinhos');
    expect(nativeText(await l10n('pt'), 'cost|0.0123|203|1'), r'Custo desta sessão: $0.0123 (≈ Rp203) · Tavily 1 pesquisa');
  });

  test('an argument that holds a pipe is kept whole in every language', () async {
    for (final code in ['en', 'id', 'ja', 'pt']) {
      final l = await l10n(code);
      expect(nativeText(l, 'wifi.failed|a|b'), contains('a|b'), reason: code);
      expect(nativeText(l, 'notice.board_error|x | y'), contains('x | y'), reason: code);
    }
  });

  test('activity codes read naturally and none is left untranslated', () async {
    expect(nativeText(await l10n('en'), 'activity.web_search'), 'Searching the web…');
    expect(nativeText(await l10n('ja'), 'activity.thinking'), '考えています…');
    expect(nativeText(await l10n('pt'), 'notice.unpaired'), startsWith('Os óculos ainda não'));
  });

  test('a date it cannot read still says the quota ran out', () async {
    final id = await l10n('id');
    expect(nativeText(id, 'error.quota|not-a-date'), 'Kuota Sora bulan ini sudah habis.');
    expect(nativeText(id, 'error.quota'), 'Kuota Sora bulan ini sudah habis.');
  });

  test('anything that is not a code shows unchanged', () async {
    final id = await l10n('id');
    for (final text in ['', 'halo', 'Sora bilang apa?', 'a|b', 'link.unknown|1', 'Maaf, Sora gagal menjawab.']) {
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
}
