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
  String get name => 'read_messages';
  @override
  String get description => 'Read the latest incoming messages (WhatsApp, SMS, Telegram, etc.) whose notification is still on the phone.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'from': stringParam('Optional: sender name to filter by.')}; // l10n-ignore: tool spec or result for the model
  @override
  List<String> get permissions => const ['Baca notifikasi (pesan)'];

  @override
  Future<String> run(ToolArgs a) async {
    final from = a.text('from').toLowerCase(); // l10n-ignore: tool spec or result for the model
    final msgs = await _messages((n) => n.content.isNotEmpty && (from.isEmpty || n.title.toLowerCase().contains(from)));
    if (msgs.isEmpty) return from.isEmpty ? 'No new messages.' : 'No new messages from $from.'; // l10n-ignore: tool spec or result for the model
    return jsonEncode([
      for (final n in msgs.take(10))
        {
          'from': n.title, // l10n-ignore: tool spec or result for the model
          'app': messagingApps[n.packageName],
          'text': n.content,
          'time': DateTime.fromMillisecondsSinceEpoch(n.timestamp).toIso8601String().substring(11, 16),
          'can_reply': n.canReply,
        },
    ]);
  }
}

class ReplyMessageTool extends PhoneTool {
  const ReplyMessageTool();
  @override
  String get name => 'reply_message';
  @override
  String get description => 'Reply to a message from someone through its notification (WhatsApp/SMS/Telegram). Confirm the reply text with the user first when unsure.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'contact': stringParam('Sender name, as shown in the notification.'), 'text': stringParam('Reply text.')};
  @override
  List<String> get required => const ['contact', 'text'];
  @override
  List<String> get permissions => const ['Baca notifikasi (pesan)'];

  @override
  Future<String> run(ToolArgs a) async {
    final who = a.text('contact').toLowerCase();
    final target = await _messages((n) => n.canReply && n.title.toLowerCase().contains(who));
    if (target.isEmpty) throw 'no message from "${a.text('contact')}" can be replied to (its notification must still be there)'; // l10n-ignore: tool spec or result for the model
    if (!await target.first.sendReply(a.text('text'))) throw 'could not send the reply'; // l10n-ignore: tool spec or result for the model
    return 'Reply sent to ${target.first.title} via ${messagingApps[target.first.packageName]}.';
  }
}
