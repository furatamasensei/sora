import 'package:equatable/equatable.dart';

/// The four times of day a medicine is taken, in the order the day runs.
const medParts = ['pagi', 'siang', 'sore', 'malam'];

/// What a dose is measured in: a whole thing (tablet, kapsul) or an amount (ml, sendok, tetes).
const medUnits = ['tablet', 'kapsul', 'ml', 'sendok', 'tetes'];

/// A day as the document's own keys write it (`YYYY-MM-DD`).
String medDateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// `HH:MM`, as the document writes a time.
String medClock(int hour, int minute) => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// How much of a medicine one dose is, in everyday fractions: ¼, ½, 1, 1½.
String medAmount(double v) {
  final whole = v.floor();
  final rest = double.parse((v - whole).toStringAsFixed(2));
  final tail = switch (rest) {
    0.25 => '¼',
    0.5 => '½',
    0.75 => '¾',
    _ => '',
  };
  if (whole == 0) return tail.isEmpty ? '0' : tail;
  return '$whole$tail';
}

/// A dose slot: the part of day and the `HH:MM` its reminder rings.
class MedSlot extends Equatable {
  const MedSlot({required this.part, required this.time});

  factory MedSlot.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    final part = '${m['part'] ?? ''}';
    final time = '${m['time'] ?? ''}';
    return MedSlot(part: medParts.contains(part) ? part : medParts.first, time: RegExp(r'^\d{2}:\d{2}$').hasMatch(time) ? time : '08:00');
  }

  final String part;

  /// `HH:MM`
  final String time;

  /// The hour and minute of [time] as minutes from midnight (a broken time sorts last).
  int get minutes {
    final parts = time.split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return h == null || m == null ? 24 * 60 : h * 60 + m;
  }

  Map<String, Object?> toJson() => {'part': part, 'time': time};

  @override
  List<Object?> get props => [part, time];
}

/// One medicine the owner takes: what it is, how much per dose, when, and from when to when.
class Medicine extends Equatable {
  const Medicine({
    required this.id,
    required this.name,
    required this.amount,
    required this.unit,
    required this.slots,
    required this.start,
    this.end,
    this.total,
    this.taken = const {},
    this.updated,
  });

  factory Medicine.fromJson(String id, Object? v) {
    final m = v is Map ? v : const {};
    final slots = <MedSlot>[
      for (final s in (m['slots'] is List ? m['slots'] as List : const [])) MedSlot.fromJson(s),
    ];
    final start = DateTime.tryParse('${m['start'] ?? ''}');
    final end = DateTime.tryParse('${m['end'] ?? ''}');
    final takenRaw = m['taken'] is Map ? m['taken'] as Map : const {};
    return Medicine(
      id: id,
      name: '${m['name'] ?? ''}',
      amount: (m['amount'] as num?)?.toDouble() ?? 1,
      unit: medUnits.contains('${m['unit'] ?? ''}') ? '${m['unit']}' : medUnits.first,
      slots: slots,
      start: start == null ? DateTime(1970) : DateTime(start.year, start.month, start.day),
      end: end == null ? null : DateTime(end.year, end.month, end.day),
      total: (m['total'] as num?)?.toDouble(),
      taken: {
        for (final e in takenRaw.entries)
          if (e.value is String) '${e.key}': '${e.value}',
      },
      updated: (m['updated'] as num?)?.toInt(),
    );
  }

  final String id;
  final String name;
  final double amount;
  final String unit;
  final List<MedSlot> slots;

  /// The first day it is taken.
  final DateTime start;

  /// The last day it is taken; null while the treatment has no end.
  final DateTime? end;

  /// How much the owner had, when the duration was worked out from it.
  final double? total;

  /// The doses already taken, keyed `YYYY-MM-DD/part`, valued `HH:MM`.
  final Map<String, String> taken;
  final int? updated;

  /// Whether a dose is scheduled on [day].
  bool onDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    if (d.isBefore(start)) return false;
    final e = end;
    return e == null || !d.isAfter(e);
  }

  /// The time the dose of [part] was taken on [day], or null while it is still open.
  String? takenAt(DateTime day, String part) => taken['${medDateKey(day)}/$part'];

  /// This medicine with the dose of [part] on [day] recorded at [time].
  Medicine withTaken(DateTime day, String part, String time) =>
      copyWith(taken: {...taken, '${medDateKey(day)}/$part': time}, updated: _now());

  /// This medicine with the dose of [part] on [day] open again.
  Medicine withoutTaken(DateTime day, String part) =>
      copyWith(taken: {...taken}..remove('${medDateKey(day)}/$part'), updated: _now());

  static int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Medicine copyWith({
    String? name,
    double? amount,
    String? unit,
    List<MedSlot>? slots,
    DateTime? start,
    DateTime? Function()? end,
    double? Function()? total,
    Map<String, String>? taken,
    int? updated,
  }) => Medicine(
    id: id,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    unit: unit ?? this.unit,
    slots: slots ?? this.slots,
    start: start ?? this.start,
    end: end != null ? end() : this.end,
    total: total != null ? total() : this.total,
    taken: taken ?? this.taken,
    updated: updated ?? this.updated,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'amount': amount,
    'unit': unit,
    'slots': [for (final s in slots) s.toJson()],
    'start': medDateKey(start),
    if (end != null) 'end': medDateKey(end!),
    if (total != null) 'total': total,
    if (taken.isNotEmpty) 'taken': taken,
    if (updated != null) 'updated': updated,
  };

  @override
  List<Object?> get props => [id, name, amount, unit, slots, start, end, total, taken, updated];
}

/// The owner's two settings, kept on the `meds` document (`_prefs`).
class MedPrefs extends Equatable {
  const MedPrefs({this.remind = true, this.gcal = false});

  factory MedPrefs.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return MedPrefs(remind: m['remind'] != false, gcal: m['gcal'] == true);
  }

  /// Dose reminders on the phone.
  final bool remind;

  /// The owner's yes to sending the dose reminders to Google Calendar; off unless they said so.
  final bool gcal;

  Map<String, Object?> toJson() => {'remind': remind, 'gcal': gcal};

  @override
  List<Object?> get props => [remind, gcal];
}

/// The whole `meds` document: every medicine and the settings.
class MedsData extends Equatable {
  const MedsData({this.meds = const {}, this.prefs = const MedPrefs()});

  factory MedsData.fromJson(Map<Object?, Object?> doc) => MedsData(
    meds: {
      for (final e in doc.entries)
        if ('${e.key}' != '_prefs' && e.value is Map) '${e.key}': Medicine.fromJson('${e.key}', e.value),
    },
    prefs: MedPrefs.fromJson(doc['_prefs']),
  );

  final Map<String, Medicine> meds;
  final MedPrefs prefs;

  @override
  List<Object?> get props => [meds, prefs];
}
