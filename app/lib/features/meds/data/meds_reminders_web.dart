import 'medicine.dart';

/// A browser tab cannot ring a dose: the Obat page still lists the day and marks it taken.
class MedsReminders {
  MedsReminders._();

  static void Function(String payload, String action)? onAction;

  static Future<void> sync(Map<String, Medicine> meds, MedPrefs prefs) async {}

  static Future<void> resync() async {}

  static void snooze(String payload, DateTime until) {}
}
