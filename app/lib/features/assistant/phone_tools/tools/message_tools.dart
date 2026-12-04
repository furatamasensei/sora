import 'dart:convert';

import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

import '../phone_tool.dart';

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

/// Message notifications still on the phone, newest first.
Future<List<ServiceNotificationEvent>> _messages(bool Function(ServiceNotificationEvent) keep) async =>
    (await NotificationListenerService.getActiveNotifications()).where((n) => messagingApps.containsKey(n.packageName) && keep(n)).toList()
      ..sort((x, y) => y.timestamp.compareTo(x.timestamp));

class ReadMessagesTool extends PhoneTool {
  const ReadMessagesTool();
  @override
  String get name => 'baca_pesan';
  @override
  String get description => 'Baca pesan masuk terbaru (WhatsApp, SMS, Telegram, dll) yang notifikasinya masih ada di HP.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'dari': stringParam('Opsional: nama pengirim untuk disaring.')}; // l10n-ignore: tool spec or result for the model
  @override
  List<String> get permissions => const ['Baca notifikasi (pesan)'];

  @override
  Future<String> run(ToolArgs a) async {
    final dari = a.text('dari').toLowerCase(); // l10n-ignore: tool spec or result for the model
    final msgs = await _messages((n) => n.content.isNotEmpty && (dari.isEmpty || n.title.toLowerCase().contains(dari)));
    if (msgs.isEmpty) return dari.isEmpty ? 'Tidak ada pesan baru.' : 'Tidak ada pesan baru dari $dari.'; // l10n-ignore: tool spec or result for the model
    return jsonEncode([
      for (final n in msgs.take(10))
        {
          'dari': n.title, // l10n-ignore: tool spec or result for the model
          'aplikasi': messagingApps[n.packageName],
          'isi': n.content,
          'jam': DateTime.fromMillisecondsSinceEpoch(n.timestamp).toIso8601String().substring(11, 16),
          'bisa_dibalas': n.canReply,
        },
    ]);
  }
}

class ReplyMessageTool extends PhoneTool {
  const ReplyMessageTool();
  @override
  String get name => 'balas_pesan';
  @override
  String get description => 'Balas pesan dari seseorang lewat notifikasinya (WhatsApp/SMS/Telegram). Konfirmasi isi pesan ke pengguna dulu kalau ragu.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'kontak': stringParam('Nama pengirim, seperti tampil di notifikasi.'), 'isi': stringParam('Isi balasan.')};
  @override
  List<String> get required => const ['kontak', 'isi'];
  @override
  List<String> get permissions => const ['Baca notifikasi (pesan)'];

  @override
  Future<String> run(ToolArgs a) async {
    final who = a.text('kontak').toLowerCase();
    final target = await _messages((n) => n.canReply && n.title.toLowerCase().contains(who));
    if (target.isEmpty) throw 'tidak ada pesan dari "${a.text('kontak')}" yang bisa dibalas (notifikasinya harus masih ada)'; // l10n-ignore: tool spec or result for the model
    if (!await target.first.sendReply(a.text('isi'))) throw 'gagal mengirim balasan'; // l10n-ignore: tool spec or result for the model
    return 'Balasan terkirim ke ${target.first.title} lewat ${messagingApps[target.first.packageName]}.';
  }
}
