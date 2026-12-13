import 'package:equatable/equatable.dart';

import '../../../l10n/app_localizations.dart';
import 'medicine.dart';

/// What a day shows in the date strip instead of its number: every dose taken, or a past day left with one open.
enum DayMark { done, missed }

/// One scheduled intake: a medicine's slot on a day.
class Dose extends Equatable {
  const Dose({required this.medicineId, required this.medicine, required this.slot, required this.date});

  final String medicineId;
  final Medicine medicine;
  final MedSlot slot;

  /// The day it falls on, its time of day dropped.
  final DateTime date;

  /// The record's own key for this dose (`<id>/<date>/<part>`).
  String get key => '$medicineId/${medDateKey(date)}/${slot.part}';

  /// The time it was taken, or null while it is still open.
  String? get takenTime => medicine.takenAt(date, slot.part);

  bool get taken => takenTime != null;

  /// The moment its reminder rings.
  DateTime get at => DateTime(date.year, date.month, date.day, slot.minutes ~/ 60, slot.minutes % 60);

  @override
  List<Object?> get props => [medicineId, slot, date, medicine];
}

/// Every dose due on [day], by time of day and then by name.
List<Dose> dosesOn(Map<String, Medicine> meds, DateTime day) {
  final d = DateTime(day.year, day.month, day.day);
  final out = <Dose>[
    for (final MapEntry(key: id, value: m) in meds.entries)
      if (m.onDay(d))
        for (final slot in m.slots) Dose(medicineId: id, medicine: m, slot: slot, date: d),
  ];
  out.sort((a, b) {
    final byTime = a.slot.minutes.compareTo(b.slot.minutes);
    return byTime != 0 ? byTime : a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase());
  });
  return out;
}

/// The strip's mark for [day]: a green check once all its doses are taken (today included), a red one for a past day
/// with any dose still open, nothing for a day with no doses.
DayMark? dayMark(Map<String, Medicine> meds, DateTime day, DateTime today) {
  final doses = dosesOn(meds, day);
  if (doses.isEmpty) return null;
  if (doses.every((d) => d.taken)) return DayMark.done;
  final d = DateTime(day.year, day.month, day.day);
  final t = DateTime(today.year, today.month, today.day);
  return d.isBefore(t) ? DayMark.missed : null;
}

/// The unit in the owner's words.
String medUnitLabel(AppLocalizations l10n, String unit) => switch (unit) {
  'kapsul' => l10n.medsUnitCapsule,
  'ml' => l10n.medsUnitMl,
  'sendok' => l10n.medsUnitSpoon,
  'tetes' => l10n.medsUnitDrop,
  _ => l10n.medsUnitTablet,
};

/// A dose in the owner's words: "½ tablet", "10 ml".
String medDoseLabel(AppLocalizations l10n, double amount, String unit) =>
    l10n.medsDose(medAmount(amount), medUnitLabel(l10n, unit));

/// The part of day in the owner's words.
String medPartLabel(AppLocalizations l10n, String part) => switch (part) {
  'siang' => l10n.medsPartNoon,
  'sore' => l10n.medsPartAfternoon,
  'malam' => l10n.medsPartNight,
  _ => l10n.medsPartMorning,
};
