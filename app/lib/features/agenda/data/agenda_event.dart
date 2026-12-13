import 'package:equatable/equatable.dart';

import '../../meds/data/med_days.dart' show Dose;
import '../../todo/data/todo_item.dart';

/// An event stored in the Sorarin built-in Agenda (`/agenda`), optionally synced with Google Calendar.
class AgendaEvent extends Equatable {
  const AgendaEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.location = '',
    this.desc = '',
    this.notifyMinutesBefore,
    this.gcalId,
    this.gcalHash,
    this.recurrence = const [],
    this.updated,
    this.done = false,
  });

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String location;
  final String desc;
  final int? notifyMinutesBefore;
  final String? gcalId;
  final String? gcalHash;
  final List<String> recurrence;
  final int? updated;

  /// Checked off in Sora; Google Calendar has no such state, so it stays here.
  final bool done;

  factory AgendaEvent.fromJson(String id, Object? v) {
    if (v is! Map) {
      final fallback = DateTime(1970);
      return AgendaEvent(id: id, title: '$v', start: fallback, end: fallback);
    }
    final startRaw = '${v['start'] ?? ''}';
    final endRaw = '${v['end'] ?? ''}';
    final allDay = v['all_day'] is bool ? v['all_day'] as bool : startRaw.length == 10;
    final start = DateTime.tryParse(startRaw)?.toLocal() ?? DateTime(1970);
    final end =
        DateTime.tryParse(endRaw)?.toLocal() ??
        (allDay ? DateTime(start.year, start.month, start.day + 1) : start.add(const Duration(hours: 1)));
    return AgendaEvent(
      id: id,
      title: '${v['title'] ?? ''}',
      start: start,
      end: end,
      allDay: allDay,
      location: v['location'] is String ? v['location'] as String : '',
      desc: v['desc'] is String ? v['desc'] as String : '',
      notifyMinutesBefore: (v['notify_minutes_before'] as num?)?.toInt(),
      gcalId: v['gcal_id'] is String ? v['gcal_id'] as String : null,
      gcalHash: v['gcal_hash'] is String ? v['gcal_hash'] as String : null,
      recurrence: v['recurrence'] is List ? [for (final r in v['recurrence'] as List) '$r'] : const [],
      updated: (v['updated'] as num?)?.toInt(),
      done: v['done'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'start': _formatIso(start, allDay),
    'end': _formatIso(end, allDay),
    if (allDay) 'all_day': true,
    if (location.isNotEmpty) 'location': location,
    if (desc.isNotEmpty) 'desc': desc,
    if (notifyMinutesBefore != null) 'notify_minutes_before': notifyMinutesBefore,
    if (gcalId != null) 'gcal_id': gcalId,
    if (gcalHash != null) 'gcal_hash': gcalHash,
    if (recurrence.isNotEmpty) 'recurrence': recurrence,
    if (updated != null) 'updated': updated,
    if (done) 'done': true,
  };

  AgendaEvent copyWith({
    String? id,
    String? title,
    DateTime? start,
    DateTime? end,
    bool? allDay,
    String? location,
    String? desc,
    int? notifyMinutesBefore,
    String? gcalId,
    String? gcalHash,
    List<String>? recurrence,
    int? updated,
    bool? done,
  }) => AgendaEvent(
    id: id ?? this.id,
    title: title ?? this.title,
    start: start ?? this.start,
    end: end ?? this.end,
    allDay: allDay ?? this.allDay,
    location: location ?? this.location,
    desc: desc ?? this.desc,
    notifyMinutesBefore: notifyMinutesBefore ?? this.notifyMinutesBefore,
    gcalId: gcalId ?? this.gcalId,
    gcalHash: gcalHash ?? this.gcalHash,
    recurrence: recurrence ?? this.recurrence,
    updated: updated ?? this.updated,
    done: done ?? this.done,
  );

  /// Whether this event (including multi-day spans and basic RRULEs) occurs on calendar [day].
  bool occursOn(DateTime day) {
    final dUtc = DateTime.utc(day.year, day.month, day.day);
    final sUtc = DateTime.utc(start.year, start.month, start.day);
    if (dUtc.isBefore(sUtc)) return false;

    final lastUtc = _lastInclusiveDayUtc();
    final rruleRaw = _findRRule();
    if (rruleRaw == null) {
      return !dUtc.isAfter(lastUtc);
    }
    final rule = _RRule.parse(rruleRaw);
    if (rule == null) {
      return !dUtc.isAfter(lastUtc);
    }

    final span = lastUtc.difference(sUtc).inDays;
    for (var offset = 0; offset <= span; offset++) {
      final candidateStart = dUtc.subtract(Duration(days: offset));
      if (candidateStart.isBefore(sUtc)) break;
      if (rule.matchesOccurrenceStart(candidateStart, sUtc, start)) return true;
    }
    return false;
  }

  DateTime _lastInclusiveDayUtc() {
    final sUtc = DateTime.utc(start.year, start.month, start.day);
    final eUtc = DateTime.utc(end.year, end.month, end.day);
    if (!eUtc.isAfter(sUtc)) return sUtc;
    if (allDay || (end.hour == 0 && end.minute == 0 && end.second == 0)) {
      return eUtc.subtract(const Duration(days: 1));
    }
    return eUtc;
  }

  String? _findRRule() {
    for (final r in recurrence) {
      final trimmed = r.trim();
      if (trimmed.toUpperCase().startsWith('RRULE:')) return trimmed.substring(6);
      if (trimmed.toUpperCase().contains('FREQ=')) return trimmed;
    }
    return null;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _formatIso(DateTime d, bool allDay) {
    final date = '${d.year}-${_two(d.month)}-${_two(d.day)}';
    return allDay ? date : '${date}T${_two(d.hour)}:${_two(d.minute)}';
  }

  @override
  List<Object?> get props => [
    id,
    title,
    start,
    end,
    allDay,
    location,
    desc,
    notifyMinutesBefore,
    gcalId,
    gcalHash,
    recurrence,
    updated,
    done,
  ];
}

/// Unified daily projection for an [AgendaEvent] or a dated [TodoItem].
class AgendaDisplayItem extends Equatable {
  const AgendaDisplayItem.event(AgendaEvent this.event)
    : listName = null,
      path = null,
      item = null,
      dose = null;

  const AgendaDisplayItem.todo({
    required String this.listName,
    required List<String> this.path,
    required TodoItem this.item,
  }) : event = null,
       dose = null;

  /// A medicine dose: shown here at its reminder time, read only (the Obat page is where it is marked).
  const AgendaDisplayItem.dose(Dose this.dose)
    : event = null,
      listName = null,
      path = null,
      item = null;

  final AgendaEvent? event;
  final String? listName;
  final List<String>? path;
  final TodoItem? item;
  final Dose? dose;

  bool get isTodo => item != null;
  bool get isDose => dose != null;
  String get title => isDose ? dose!.medicine.name : isTodo ? item!.text : event!.title;
  bool get isDone => isDose ? dose!.taken : isTodo && item!.done;
  bool get allDay => isDose ? false : isTodo ? !item!.dueHasTime : event!.allDay;
  bool get isSyncedToGoogle => isDose ? false : (isTodo ? item!.gcalId : event!.gcalId) != null;

  String get timeLabel {
    if (isDose) return dose!.slot.time;
    if (allDay) return 'Seharian';
    String hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (isTodo) return hhmm(item!.due!);
    final s = hhmm(event!.start);
    final e = hhmm(event!.end);
    return s == e && _sameDay(event!.start, event!.end) ? s : '$s - $e';
  }

  /// Minutes from midnight on [day] for chronological sorting of timed entries.
  int sortMinutesOn(DateTime day) {
    if (isDose) return dose!.slot.minutes;
    if (allDay) return -1;
    if (isTodo) {
      final d = item!.due!;
      return d.hour * 60 + d.minute;
    }
    final ev = event!;
    final isRecurring = ev._findRRule() != null;
    if (isRecurring || _sameDay(ev.start, day)) {
      return ev.start.hour * 60 + ev.start.minute;
    }
    return 0;
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  List<Object?> get props => [event, listName, path, item, dose];
}

class _ByDay {
  const _ByDay(this.weekday, [this.ordinal]);
  final int weekday;
  final int? ordinal;

  static const _map = {
    'MO': DateTime.monday,
    'TU': DateTime.tuesday,
    'WE': DateTime.wednesday,
    'TH': DateTime.thursday,
    'FR': DateTime.friday,
    'SA': DateTime.saturday,
    'SU': DateTime.sunday,
  };

  static _ByDay? parse(String token) {
    final m = RegExp(r'^([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)$').firstMatch(token.trim().toUpperCase());
    if (m == null) return null;
    final ord = m.group(1) != null ? int.tryParse(m.group(1)!) : null;
    final wd = _map[m.group(2)!];
    return wd == null ? null : _ByDay(wd, ord);
  }
}

class _RRule {
  const _RRule({
    required this.freq,
    required this.interval,
    this.count,
    this.until,
    this.untilDateOnly = false,
    this.byDays = const [],
  });

  final String freq;
  final int interval;
  final int? count;
  final DateTime? until;
  final bool untilDateOnly;
  final List<_ByDay> byDays;

  static _RRule? parse(String raw) {
    final parts = <String, String>{};
    for (final pair in raw.split(';')) {
      final idx = pair.indexOf('=');
      if (idx <= 0) continue;
      parts[pair.substring(0, idx).trim().toUpperCase()] = pair.substring(idx + 1).trim();
    }
    final freq = parts['FREQ']?.toUpperCase();
    if (freq != 'DAILY' && freq != 'WEEKLY' && freq != 'MONTHLY' && freq != 'YEARLY') return null;
    final interval = (int.tryParse(parts['INTERVAL'] ?? '') ?? 1).clamp(1, 10000);
    final count = int.tryParse(parts['COUNT'] ?? '');
    final (until, dateOnly) = _parseUntil(parts['UNTIL']);
    final byDays = <_ByDay>[];
    if (parts['BYDAY'] != null) {
      for (final tok in parts['BYDAY']!.split(',')) {
        final parsed = _ByDay.parse(tok);
        if (parsed != null) byDays.add(parsed);
      }
    }
    return _RRule(
      freq: freq!,
      interval: interval,
      count: count,
      until: until,
      untilDateOnly: dateOnly,
      byDays: byDays,
    );
  }

  static (DateTime?, bool) _parseUntil(String? raw) {
    if (raw == null || raw.isEmpty) return (null, false);
    final clean = raw.trim().toUpperCase();
    if (RegExp(r'^\d{8}$').hasMatch(clean)) {
      final y = int.parse(clean.substring(0, 4));
      final m = int.parse(clean.substring(4, 6));
      final d = int.parse(clean.substring(6, 8));
      return (DateTime(y, m, d), true);
    }
    final dt = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z)?$').firstMatch(clean);
    if (dt != null) {
      final y = int.parse(dt.group(1)!);
      final m = int.parse(dt.group(2)!);
      final d = int.parse(dt.group(3)!);
      final hh = int.parse(dt.group(4)!);
      final mm = int.parse(dt.group(5)!);
      final ss = int.parse(dt.group(6)!);
      final isUtc = dt.group(7) == 'Z';
      return (isUtc ? DateTime.utc(y, m, d, hh, mm, ss).toLocal() : DateTime(y, m, d, hh, mm, ss), false);
    }
    return (DateTime.tryParse(raw)?.toLocal(), false);
  }

  bool _withinUntil(DateTime occUtc, DateTime eventStart) {
    final u = until;
    if (u == null) return true;
    if (untilDateOnly) {
      return !occUtc.isAfter(DateTime.utc(u.year, u.month, u.day));
    }
    final occLocal = DateTime(occUtc.year, occUtc.month, occUtc.day, eventStart.hour, eventStart.minute, eventStart.second);
    return !occLocal.isAfter(u);
  }

  bool matchesOccurrenceStart(DateTime occUtc, DateTime sUtc, DateTime eventStart) {
    if (occUtc.isBefore(sUtc)) return false;
    if (!_withinUntil(occUtc, eventStart)) return false;

    final maxCount = count;
    if (maxCount != null && maxCount <= 0) return false;

    switch (freq) {
      case 'DAILY':
        final diff = occUtc.difference(sUtc).inDays;
        if (diff % interval != 0) return false;
        if (byDays.isNotEmpty && !byDays.any((b) => b.weekday == occUtc.weekday)) return false;
        if (maxCount == null) return true;
        if (byDays.isEmpty) return (diff ~/ interval) + 1 <= maxCount;
        var seen = 0;
        for (var d = 0; d <= diff; d += interval) {
          final cur = sUtc.add(Duration(days: d));
          if (byDays.any((b) => b.weekday == cur.weekday)) {
            seen++;
            if (seen > maxCount) return false;
          }
        }
        return true;

      case 'WEEKLY':
        final days = byDays.isEmpty ? {sUtc.weekday} : byDays.map((b) => b.weekday).toSet();
        if (!days.contains(occUtc.weekday)) return false;
        final sWeek = sUtc.subtract(Duration(days: sUtc.weekday - 1));
        final oWeek = occUtc.subtract(Duration(days: occUtc.weekday - 1));
        final weekDiff = oWeek.difference(sWeek).inDays ~/ 7;
        if (weekDiff < 0 || weekDiff % interval != 0) return false;
        if (maxCount == null) return true;
        final k = weekDiff ~/ interval;
        final int seen;
        if (k == 0) {
          seen = days.where((wd) => wd >= sUtc.weekday && wd <= occUtc.weekday).length;
        } else {
          final firstWeek = days.where((wd) => wd >= sUtc.weekday).length;
          final lastWeek = days.where((wd) => wd <= occUtc.weekday).length;
          seen = firstWeek + (k - 1) * days.length + lastWeek;
        }
        return seen <= maxCount;

      case 'MONTHLY':
        final mDiff = (occUtc.year - sUtc.year) * 12 + (occUtc.month - sUtc.month);
        if (mDiff < 0 || mDiff % interval != 0) return false;
        if (!_matchesMonthDay(occUtc, sUtc)) return false;
        if (maxCount == null) return true;
        var seen = 0;
        for (var m = 0; m <= mDiff; m += interval) {
          final ym = DateTime.utc(sUtc.year, sUtc.month + m, 1);
          for (final day in _monthMatchingDays(ym.year, ym.month, sUtc)) {
            final cur = DateTime.utc(ym.year, ym.month, day);
            if (cur.isBefore(sUtc) || cur.isAfter(occUtc)) continue;
            seen++;
            if (seen > maxCount) return false;
          }
        }
        return true;

      case 'YEARLY':
        final yDiff = occUtc.year - sUtc.year;
        if (yDiff < 0 || yDiff % interval != 0) return false;
        if (occUtc.month != sUtc.month || occUtc.day != sUtc.day) return false;
        if (maxCount == null) return true;
        var seen = 0;
        for (var y = sUtc.year; y <= occUtc.year; y += interval) {
          if (sUtc.day <= _daysInMonth(y, sUtc.month)) {
            seen++;
            if (seen > maxCount) return false;
          }
        }
        return true;

      default:
        return false;
    }
  }

  bool _matchesMonthDay(DateTime occUtc, DateTime sUtc) {
    if (byDays.isEmpty) return occUtc.day == sUtc.day;
    return _monthMatchingDays(occUtc.year, occUtc.month, sUtc).contains(occUtc.day);
  }

  List<int> _monthMatchingDays(int year, int month, DateTime sUtc) {
    final dim = _daysInMonth(year, month);
    if (byDays.isEmpty) {
      return sUtc.day <= dim ? [sUtc.day] : const [];
    }
    final out = <int>{};
    for (final b in byDays) {
      final matching = [
        for (var d = 1; d <= dim; d++)
          if (DateTime.utc(year, month, d).weekday == b.weekday) d,
      ];
      if (b.ordinal == null) {
        out.addAll(matching);
      } else if (b.ordinal! > 0 && b.ordinal! <= matching.length) {
        out.add(matching[b.ordinal! - 1]);
      } else if (b.ordinal! < 0 && -b.ordinal! <= matching.length) {
        out.add(matching[matching.length + b.ordinal!]);
      }
    }
    return out.toList()..sort();
  }

  static int _daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;
}
