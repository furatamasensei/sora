import 'package:equatable/equatable.dart';

import 'txn.dart';

enum Period {
  today('Hari ini'),
  week('Minggu ini'),
  month('Bulan ini'),
  lastMonth('Bulan lalu'),
  threeMonths('3 bulan'),
  year('Tahun ini'),
  custom('Pilih tanggal');

  const Period(this.label);
  final String label;
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// The dashboard's filter: a period (always shown), and the rest from the filter sheet.
class FinFilter extends Equatable {
  const FinFilter({
    this.period = Period.month,
    this.from,
    this.to,
    this.compare = true,
    this.type = 'all',
    this.cats = const {},
    this.need,
    this.methods = const {},
    this.merchant = '',
    this.minAmount,
    this.maxAmount,
    this.tags = const {},
    this.weekend,
    this.sources = const {},
  });
  final Period period;

  /// The custom period's days.
  final DateTime? from;
  final DateTime? to;

  /// Show the change against the period before.
  final bool compare;

  /// `all`, `in` or `out`.
  final String type;
  final Set<String> cats;

  /// true = needs only, false = wants only.
  final bool? need;
  final Set<String> methods;
  final String merchant;
  final int? minAmount;
  final int? maxAmount;
  final Set<String> tags;

  /// true = weekends only, false = weekdays only.
  final bool? weekend;
  final Set<String> sources;

  /// The first and last day (inclusive) of the period on `now`.
  (DateTime, DateTime) range(DateTime now) {
    final today = _d(now);
    return switch (period) {
      Period.today => (today, today),
      Period.week => (today.subtract(Duration(days: today.weekday - 1)), today),
      Period.month => (DateTime(today.year, today.month), today),
      Period.lastMonth => (DateTime(today.year, today.month - 1), DateTime(today.year, today.month, 0)),
      Period.threeMonths => (DateTime(today.year, today.month - 2), today),
      Period.year => (DateTime(today.year), today),
      Period.custom => (_d(from ?? today), _d(to ?? today)),
    };
  }

  /// The period before, for comparing: the same days of the previous month or year for those, else just as long
  /// right before.
  (DateTime, DateTime) previous(DateTime now) {
    final (a, b) = range(now);
    DateTime back(DateTime t, int months) {
      final last = DateTime(t.year, t.month - months + 1, 0).day;
      return DateTime(t.year, t.month - months, t.day.clamp(1, last));
    }

    return switch (period) {
      Period.month ||
      Period.lastMonth => (back(a, 1), period == Period.lastMonth ? DateTime(a.year, a.month, 0) : back(b, 1)),
      Period.threeMonths => (back(a, 3), back(b, 3)),
      Period.year => (DateTime(a.year - 1), back(b, 12)),
      _ => (a.subtract(Duration(days: days(now))), a.subtract(const Duration(days: 1))),
    };
  }

  /// How many days the period spans.
  int days(DateTime now) {
    final (a, b) = range(now);
    return DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays + 1;
  }

  /// Whether `t` passes every filter except the period.
  bool matches(Txn t) {
    if (type != 'all' && t.type != type) return false;
    if (cats.isNotEmpty && !cats.contains(t.cat) && !t.items.any((i) => cats.contains(i.cat))) return false;
    if (need != null && (t.income || t.need != need)) return false;
    if (methods.isNotEmpty && !methods.contains(t.method)) return false;
    if (merchant.trim().isNotEmpty && !t.label.toLowerCase().contains(merchant.trim().toLowerCase())) return false;
    if (minAmount != null && t.amount < minAmount!) return false;
    if (maxAmount != null && t.amount > maxAmount!) return false;
    if (tags.isNotEmpty && !t.tags.any(tags.contains)) return false;
    if (weekend != null && (t.day.weekday >= DateTime.saturday) != weekend) return false;
    if (sources.isNotEmpty && !sources.contains(t.src)) return false;
    return true;
  }

  static bool within(Txn t, (DateTime, DateTime) r) => !t.day.isBefore(r.$1) && !t.day.isAfter(r.$2);

  /// How many filters besides the period are on.
  int get active => [
    type != 'all',
    cats.isNotEmpty,
    need != null,
    methods.isNotEmpty,
    merchant.trim().isNotEmpty,
    minAmount != null || maxAmount != null,
    tags.isNotEmpty,
    weekend != null,
    sources.isNotEmpty,
  ].where((b) => b).length;

  FinFilter copyWith({
    Period? period,
    DateTime? from,
    DateTime? to,
    bool? compare,
    String? type,
    Set<String>? cats,
    bool? Function()? need,
    Set<String>? methods,
    String? merchant,
    int? Function()? minAmount,
    int? Function()? maxAmount,
    Set<String>? tags,
    bool? Function()? weekend,
    Set<String>? sources,
  }) => FinFilter(
    period: period ?? this.period,
    from: from ?? this.from,
    to: to ?? this.to,
    compare: compare ?? this.compare,
    type: type ?? this.type,
    cats: cats ?? this.cats,
    need: need == null ? this.need : need(),
    methods: methods ?? this.methods,
    merchant: merchant ?? this.merchant,
    minAmount: minAmount == null ? this.minAmount : minAmount(),
    maxAmount: maxAmount == null ? this.maxAmount : maxAmount(),
    tags: tags ?? this.tags,
    weekend: weekend == null ? this.weekend : weekend(),
    sources: sources ?? this.sources,
  );

  /// Everything but the period back to the default.
  FinFilter cleared() => FinFilter(period: period, from: from, to: to, compare: compare);

  Map<String, Object?> toJson() => {
    'period': period.name,
    'from': from?.toIso8601String(),
    'to': to?.toIso8601String(),
    'compare': compare,
    'type': type,
    'cats': [...cats],
    'need': need,
    'methods': [...methods],
    'merchant': merchant,
    'min': minAmount,
    'max': maxAmount,
    'tags': [...tags],
    'weekend': weekend,
    'sources': [...sources],
  };

  factory FinFilter.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    Set<String> set(String k) => {for (final s in (m[k] as List?) ?? const []) '$s'};
    return FinFilter(
      period: Period.values.firstWhere((p) => p.name == m['period'], orElse: () => Period.month),
      from: DateTime.tryParse('${m['from']}'),
      to: DateTime.tryParse('${m['to']}'),
      compare: m['compare'] != false,
      type: const {'in', 'out'}.contains(m['type']) ? m['type'] as String : 'all',
      cats: set('cats'),
      need: m['need'] as bool?,
      methods: set('methods'),
      merchant: '${m['merchant'] ?? ''}',
      minAmount: (m['min'] as num?)?.toInt(),
      maxAmount: (m['max'] as num?)?.toInt(),
      tags: set('tags'),
      weekend: m['weekend'] as bool?,
      sources: set('sources'),
    );
  }

  @override
  List<Object?> get props => [
    period,
    from,
    to,
    compare,
    type,
    cats,
    need,
    methods,
    merchant,
    minAmount,
    maxAmount,
    tags,
    weekend,
    sources,
  ];
}
