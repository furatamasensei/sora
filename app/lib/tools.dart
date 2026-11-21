// What this phone adds to Yui: messages, calls, calendar, music, navigation. Each tool is an OpenAI
// function spec (sent to the glasses on connect) plus its implementation. Results are short Indonesian
// text the model turns into a spoken answer.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:url_launcher/url_launcher.dart';

/// Messaging apps whose notifications count as "messages".
const messagingApps = {
  'com.whatsapp': 'WhatsApp',
  'com.whatsapp.w4b': 'WhatsApp Business',
  'org.telegram.messenger': 'Telegram',
  'com.google.android.apps.messaging': 'SMS',
  'com.samsung.android.messaging': 'SMS',
  'com.android.mms': 'SMS',
  'com.instagram.android': 'Instagram',
  'com.facebook.orca': 'Messenger',
  'jp.naver.line.android': 'LINE',
  'com.discord': 'Discord',
};

/// The song to play from a YouTube Music (InnerTube) search response, or null: the most-played one whose
/// title is in [query] (so "negoro angin" picks the original over covers, not another hit by the same
/// artist); if no title matches, YouTube Music's first result.
String? mostPlayedSongId(Map<String, dynamic> resp, String query) {
  String? first, best;
  var bestPlays = -1.0;
  final asked = _words(query);
  String col(List cols, int i) =>
      ((cols[i]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?) ?? const [])
          .map((x) => x['text'])
          .join();
  try {
    final sections =
        resp['contents']['tabbedSearchResultsRenderer']['tabs'][0]['tabRenderer']['content']['sectionListRenderer']['contents']
            as List;
    for (final s in sections) {
      for (final item in (s['musicShelfRenderer']?['contents'] as List?) ?? const []) {
        final r = item['musicResponsiveListItemRenderer'];
        final id = r?['playlistItemData']?['videoId'];
        if (id is! String) continue;
        first ??= id;
        final cols = (r['flexColumns'] as List?) ?? const [];
        if (cols.isEmpty) continue;
        final title = _words(col(cols, 0).replaceAll(RegExp(r'[(\[].*?[)\]]'), ''));
        if (title.isEmpty || !asked.containsAll(title)) continue;
        final plays = _plays(col(cols, cols.length - 1));
        if (plays > bestPlays) (best, bestPlays) = (id, plays);
      }
    }
  } catch (_) {}
  return best ?? first;
}

Set<String> _words(String s) =>
    s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toSet();

/// "133M plays" → 133e6; 0 when there is no count (English UI, `hl: en`).
double _plays(String s) {
  final m = RegExp(r'([\d.]+)\s*([KMB]?)\s+plays').firstMatch(s);
  if (m == null) return 0;
  return double.parse(m[1]!) * const {'': 1, 'K': 1e3, 'M': 1e6, 'B': 1e9}[m[2]]!;
}

/// Looks a song up on YouTube Music's web API (unofficial, no key); null on any failure.
Future<String?> _searchSong(String query) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.postUrl(
      Uri.parse('https://music.youtube.com/youtubei/v1/search?prettyPrint=false'),
    );
    req.headers
      ..contentType = ContentType.json
      ..set('Origin', 'https://music.youtube.com');
    req.write(
      jsonEncode({
        'context': {
          'client': {'clientName': 'WEB_REMIX', 'clientVersion': '1.20241127.01.00', 'hl': 'en', 'gl': 'ID'},
        },
        'query': query,
        'params': 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D', // "Songs" filter
      }),
    );
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    return mostPlayedSongId(
      jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>,
      query,
    );
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

const _media = MethodChannel('yui/media');
const _calendar = MethodChannel('yui/calendar');
const _alarm = MethodChannel('yui/alarm');

/// ISO weekdays (Monday = 1 … Sunday = 7) → java.util.Calendar numbers (Sunday = 1), as AlarmClock.EXTRA_DAYS wants.
List<int> alarmDays(List<int> isoDays) =>
    isoDays.where((d) => d >= 1 && d <= 7).map((d) => d % 7 + 1).toSet().toList();

Map<String, dynamic> _fn(
  String name,
  String desc,
  Map<String, dynamic> props, [
  List<String> required = const [],
]) => {
  'type': 'function',
  'function': {
    'name': name,
    'description': '$desc (dari HP)',
    'parameters': {'type': 'object', 'properties': props, 'required': required},
  },
};

Map<String, dynamic> _s(String d) => {'type': 'string', 'description': d};

final List<Map<String, dynamic>> phoneTools = [
  _fn(
    'baca_pesan',
    'Baca pesan masuk terbaru (WhatsApp, SMS, Telegram, dll) yang notifikasinya masih ada di HP.',
    {'dari': _s('Opsional: nama pengirim untuk disaring.')},
  ),
  _fn(
    'balas_pesan',
    'Balas pesan dari seseorang lewat notifikasinya (WhatsApp/SMS/Telegram). Konfirmasi isi pesan ke pengguna dulu kalau ragu.',
    {'kontak': _s('Nama pengirim, seperti tampil di notifikasi.'), 'isi': _s('Isi balasan.')},
    ['kontak', 'isi'],
  ),
  _fn('telepon', 'Telepon seseorang dari kontak HP.', {'kontak': _s('Nama kontak.')}, ['kontak']),
  _fn(
    'cek_kalender',
    'Lihat acara di kalender HP pada rentang waktu tertentu (untuk "aku kosong nggak", "jadwalku besok").',
    {
      'mulai': _s('Awal rentang, ISO 8601 lokal, mis. 2026-11-21T00:00.'),
      'selesai': _s('Akhir rentang, ISO 8601 lokal.'),
    },
    ['mulai', 'selesai'],
  ),
  _fn(
    'tambah_acara',
    'Tambah acara ke kalender HP.',
    {
      'judul': _s('Judul acara.'),
      'mulai': _s('Mulai, ISO 8601 lokal.'),
      'selesai': _s('Selesai, ISO 8601 lokal.'),
      'lokasi': _s('Opsional: tempat.'),
    },
    ['judul', 'mulai', 'selesai'],
  ),
  _fn(
    'pasang_alarm',
    'Pasang alarm di app Jam HP (berbunyi walau HP terkunci). Untuk "bangunin aku jam 5", "alarm jam 7 tiap hari kerja".',
    {
      'jam': {'type': 'integer', 'description': '0-23, waktu lokal.'},
      'menit': {'type': 'integer', 'description': '0-59.'},
      'label': _s('Opsional: nama alarm.'),
      'hari': {
        'type': 'array',
        'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
        'description': 'Opsional: hari berulang, ISO (1 = Senin … 7 = Minggu). Kosong = sekali saja.',
      },
    },
    ['jam', 'menit'],
  ),
  _fn(
    'pengingat',
    'Buat pengingat: notifikasi di HP pada waktu tertentu (tersimpan di kalender). Untuk "ingetin aku …", termasuk "10 menit lagi" (hitung dari jam sekarang).',
    {'isi': _s('Apa yang diingatkan.'), 'waktu': _s('Kapan, ISO 8601 lokal, mis. 2026-11-21T15:30.')},
    ['isi', 'waktu'],
  ),
  _fn(
    'putar_musik',
    'Cari dan putar musik di HP (YouTube Music).',
    {'cari': _s('Judul lagu/album/artis.')},
    ['cari'],
  ),
  _fn(
    'kontrol_musik',
    'Kontrol musik yang sedang diputar di HP.',
    {
      'aksi': {
        'type': 'string',
        'enum': ['putar', 'jeda', 'berikutnya', 'sebelumnya'],
      },
    },
    ['aksi'],
  ),
  _fn(
    'navigasi',
    'Mulai navigasi Google Maps di HP ke suatu tujuan.',
    {
      'tujuan': _s('Alamat atau nama tempat.'),
      'moda': {
        'type': 'string',
        'enum': ['jalan', 'motor', 'mobil'],
        'description': 'Default mobil.',
      },
    },
    ['tujuan'],
  ),
];

Future<String> runPhoneTool(String name, Map<String, dynamic> a) async {
  String arg(String k) => (a[k] ?? '').toString().trim();
  switch (name) {
    case 'baca_pesan':
      final all = await NotificationListenerService.getActiveNotifications();
      final dari = arg('dari').toLowerCase();
      final msgs =
          all
              .where((n) => messagingApps.containsKey(n.packageName) && n.content.isNotEmpty)
              .where((n) => dari.isEmpty || n.title.toLowerCase().contains(dari))
              .toList()
            ..sort((x, y) => y.timestamp.compareTo(x.timestamp));
      if (msgs.isEmpty) return dari.isEmpty ? 'Tidak ada pesan baru.' : 'Tidak ada pesan baru dari $dari.';
      return jsonEncode(
        msgs
            .take(10)
            .map(
              (n) => {
                'dari': n.title,
                'aplikasi': messagingApps[n.packageName],
                'isi': n.content,
                'jam': DateTime.fromMillisecondsSinceEpoch(n.timestamp).toIso8601String().substring(11, 16),
                'bisa_dibalas': n.canReply,
              },
            )
            .toList(),
      );
    case 'balas_pesan':
      final who = arg('kontak').toLowerCase();
      final all = await NotificationListenerService.getActiveNotifications();
      final target =
          all
              .where(
                (n) =>
                    messagingApps.containsKey(n.packageName) &&
                    n.canReply &&
                    n.title.toLowerCase().contains(who),
              )
              .toList()
            ..sort((x, y) => y.timestamp.compareTo(x.timestamp));
      if (target.isEmpty)
        throw 'tidak ada pesan dari "${arg('kontak')}" yang bisa dibalas (notifikasinya harus masih ada)';
      final ok = await target.first.sendReply(arg('isi'));
      if (!ok) throw 'gagal mengirim balasan';
      return 'Balasan terkirim ke ${target.first.title} lewat ${messagingApps[target.first.packageName]}.';
    case 'telepon':
      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone},
        filter: ContactFilter.name(arg('kontak')),
      );
      final c = contacts.where((c) => c.phones.isNotEmpty).firstOrNull;
      if (c == null) throw 'kontak "${arg('kontak')}" tidak ditemukan atau tidak punya nomor';
      final number = c.phones.first.normalizedNumber ?? c.phones.first.number;
      final ok = await FlutterPhoneDirectCaller.callNumber(number) ?? false;
      if (!ok) throw 'gagal menelepon';
      return 'Menelepon ${c.displayName ?? arg('kontak')} ($number).';
    case 'cek_kalender':
      final from = DateTime.parse(arg('mulai')), to = DateTime.parse(arg('selesai'));
      final rows =
          await _calendar.invokeListMethod<Map>('events', {
            'from': from.millisecondsSinceEpoch,
            'to': to.millisecondsSinceEpoch,
          }) ??
          [];
      String t(dynamic ms) =>
          DateTime.fromMillisecondsSinceEpoch(ms as int).toIso8601String().substring(0, 16);
      final events = rows
          .map(
            (e) => {
              'judul': e['title'] ?? '(tanpa judul)',
              'mulai': e['allDay'] == true ? '${t(e['begin']).substring(0, 10)} (seharian)' : t(e['begin']),
              'selesai': t(e['end']),
              if ((e['location'] ?? '').toString().isNotEmpty) 'lokasi': e['location'],
            },
          )
          .toList();
      return events.isEmpty ? 'Tidak ada acara di rentang itu (kosong).' : jsonEncode(events);
    case 'tambah_acara':
      final name = await _calendar.invokeMethod<String>('add', {
        'title': arg('judul'),
        'start': DateTime.parse(arg('mulai')).millisecondsSinceEpoch,
        'end': DateTime.parse(arg('selesai')).millisecondsSinceEpoch,
        'location': arg('lokasi'),
      });
      return 'Acara "${arg('judul')}" ditambahkan ke kalender $name.';
    case 'pasang_alarm':
      final h = (a['jam'] as num).toInt(), m = (a['menit'] as num).toInt();
      if (h < 0 || h > 23 || m < 0 || m > 59) throw 'jam/menit tidak valid';
      final days = alarmDays(
        ((a['hari'] as List?) ?? const []).whereType<num>().map((d) => d.toInt()).toList(),
      );
      await _alarm.invokeMethod('set', {'hour': h, 'minute': m, 'label': arg('label'), 'days': days});
      final hhmm = '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      return 'Alarm $hhmm dipasang${days.isEmpty ? '' : ' (berulang)'} di app Jam.';
    case 'pengingat':
      final at = DateTime.parse(arg('waktu'));
      final name = await _calendar.invokeMethod<String>('add', {
        'title': arg('isi'),
        'start': at.millisecondsSinceEpoch,
        'end': at.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        'location': '',
        'remindMinutes': 0,
      });
      return 'Pengingat "${arg('isi')}" dipasang ${arg('waktu')} (kalender $name).';
    case 'putar_musik':
      final id = await _searchSong(arg('cari'));
      final uri = Uri.parse(
        id != null
            ? 'https://music.youtube.com/watch?v=$id'
            : 'https://music.youtube.com/search?q=${Uri.encodeQueryComponent(arg('cari'))}',
      );
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication))
        throw 'tidak bisa membuka YouTube Music';
      return id != null
          ? 'Memutar "${arg('cari')}" di YouTube Music.'
          : 'Lagu tidak ketemu otomatis; YouTube Music dibuka dengan pencarian "${arg('cari')}".';
    case 'kontrol_musik':
      await _media.invokeMethod('key', {'aksi': arg('aksi')});
      return 'Musik: ${arg('aksi')}.';
    case 'navigasi':
      final mode = {'jalan': 'w', 'motor': 'l', 'mobil': 'd'}[arg('moda')] ?? 'd';
      final uri = Uri.parse('google.navigation:q=${Uri.encodeQueryComponent(arg('tujuan'))}&mode=$mode');
      if (!await launchUrl(uri)) throw 'Google Maps tidak tersedia';
      return 'Navigasi ke ${arg('tujuan')} dimulai di Google Maps.';
  }
  throw 'tool $name tidak dikenal di HP';
}
