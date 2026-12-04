// Which reminders the owner has already seen, on this device only: opening the notifications page marks them all
// read, and an id that is no longer in the list is forgotten with it.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ReminderStore {
  const ReminderStore();

  static const _key = 'reminders_seen';

  Future<Set<String>> seen() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return {};
      final list = jsonDecode(raw);
      return list is List ? {for (final id in list) '$id'} : {};
    } catch (_) {
      return {}; // no preferences on this device (a test): nothing is read yet
    }
  }

  /// Marks [current] read and forgets every id that has left the list since.
  Future<void> markRead(Iterable<String> current) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(current.toSet().toList()));
    } catch (_) {}
  }
}
