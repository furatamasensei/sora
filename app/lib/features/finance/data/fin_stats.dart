// Everything the dashboard shows, computed from the records (pure, so it is tested without a screen).
import 'package:flutter/widgets.dart' show Locale;

import '../../../l10n/app_localizations.dart';
import 'categories.dart' show catLabelFor, loanCat;
import 'fin_filter.dart';
import 'txn.dart';

enum InsightKind { leak, over, maximize }

class Insight {
  const Insight(this.kind, this.title, this.detail);
  final InsightKind kind;
  final String title;
  final String detail;
}

typedef Bucket = ({DateTime start, int inc, int out});
typedef Merchant = ({String name, int total, int count});
typedef Recurring = ({String merchant, String cat, int amount, int months});
typedef BudgetUse = ({String cat, int budget, int spent});

/// Spending under this is a "small" one; many of them add up to a leak.
const smallSpend = 50000;

String rupiah(num v) {
  final s = v.abs().round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${v < 0 ? '-' : ''}Rp$s';
}

/// A record's title: merchant, else note, else category.
String txnTitle(Txn t) => (t.merchant?.isNotEmpty ?? false)
    ? t.merchant!
    : (t.note?.isNotEmpty ?? false)
    ? t.note!
    : t.cat;

/// Short form for chart axes: 1,2jt, 850rb.
String rupiahShort(num v) {
  final a = v.abs();
  final s = a >= 1e9
      ? '${_trim(a / 1e9)}M'
      : a >= 1e6
      ? '${_trim(a / 1e6)}jt'
      : a >= 1e3
      ? '${_trim(a / 1e3)}rb'
      : '${a.round()}';
  return v < 0 ? '-$s' : s;
}

String _trim(num v) =>
    (v >= 10 ? v.round().toString() : v.toStringAsFixed(1)).replaceAll('.0', '').replaceAll('.', ',');

/// A spending record's money per category: split by its receipt lines when they carry categories (scaled to what was
/// paid, so discounts and tax land proportionally), else all in its own category.
Map<String, int> catSplit(Txn t) {
  final lines = t.items.where((i) => i.cat != null && i.price > 0).toList();
  final sum = lines.fold<int>(0, (s, i) => s + i.price);
  if (lines.isEmpty || sum == 0) return {t.cat: t.amount};
  final out = <String, int>{};
  var given = 0;
  for (final (n, i) in lines.indexed) {
    final share = n == lines.length - 1 ? t.amount - given : (t.amount * i.price / sum).round();
    given += share;
    out[i.cat!] = (out[i.cat!] ?? 0) + share;
  }
  return out;
}

class FinStats {
  FinStats._(this.filter, this.now, this.shown, this.before, this.all, this.budgetsMonthly, this._l10n, this._money)
    : money = [
        for (final t in shown)
          if (t.cat != loanCat) t,
      ];

  /// The app's texts and money format for the insights; Indonesian when not given (the plain formatter, for tests).
  final AppLocalizations _l10n;
  final String Function(num) _money;

  /// `all` the records, filtered by `filter` (period and the rest) on `now`.
  factory FinStats.of(
    Iterable<Txn> all,
    FinFilter filter,
    DateTime now, {
    Map<String, int> budgets = const {},
    AppLocalizations? l10n,
    String Function(num)? money,
  }) {
    final list = all.where((t) => !t.reading).toList();
    // loans (debts' mirror records) are money that changed hands: listed, never in a total, budget or insight
    final counted = [
      for (final t in list)
        if (t.cat != loanCat) t,
    ];
    final r = filter.range(now);
    final p = filter.previous(now);
    final shown = [
      for (final t in list)
        if (FinFilter.within(t, r) && filter.matches(t)) t,
    ]..sort((a, b) => b.at.compareTo(a.at));
    final before = [
      for (final t in counted)
        if (FinFilter.within(t, p) && filter.matches(t)) t,
    ];
    return FinStats._(
      filter,
      now,
      shown,
      before,
      counted,
      budgets,
      l10n ?? lookupAppLocalizations(const Locale('id')),
      money ?? rupiah,
    );
  }

  final FinFilter filter;
  final DateTime now;

  /// The records in the period passing the filter, newest first (loans included, as listed).
  final List<Txn> shown;

  /// `shown` without loans: what every total, chart and insight counts.
  final List<Txn> money;
  final List<Txn> before;
  final List<Txn> all;
  final Map<String, int> budgetsMonthly;

  static int _sum(Iterable<Txn> l, bool income) => l.where((t) => t.income == income).fold(0, (s, t) => s + t.amount);

  late final int income = _sum(money, true);
  late final int spending = _sum(money, false);
  int get net => income - spending;

  /// What part of the income was kept; null without income.
  double? get savingsRate => income == 0 ? null : net / income;

  late final int prevIncome = _sum(before, true);
  late final int prevSpending = _sum(before, false);

  /// The change from `was` to `now` as a fraction; null when there was nothing before.
  static double? change(int now, int was) => was == 0 ? null : (now - was) / was.abs();

  late final Map<String, int> spendingByCat = _byCat(money.where((t) => !t.income));
  late final Map<String, int> incomeByCat = _byCat(money.where((t) => t.income));

  static Map<String, int> _byCat(Iterable<Txn> l) {
    final m = <String, int>{};
    for (final t in l) {
      catSplit(t).forEach((c, a) {
        if (a > 0) m[c] = (m[c] ?? 0) + a; // a draft still to complete (0) is no slice
      });
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// Days for a month or less, weeks (from Monday) up to ~3 months, months beyond.
  String get bucketUnit {
    final d = filter.days(now);
    return d <= 31
        ? 'day'
        : d <= 92
        ? 'week'
        : 'month';
  }

  DateTime _bucketOf(DateTime d) => switch (bucketUnit) {
    'day' => d,
    'week' => d.subtract(Duration(days: d.weekday - 1)),
    _ => DateTime(d.year, d.month),
  };

  /// Income and spending per bucket over the whole period, empty buckets included.
  late final List<Bucket> series = () {
    final (a, b) = filter.range(now);
    final starts = <DateTime>[];
    for (var d = _bucketOf(a); !d.isAfter(b);) {
      starts.add(d);
      d = switch (bucketUnit) {
        'day' => DateTime(d.year, d.month, d.day + 1),
        'week' => DateTime(d.year, d.month, d.day + 7),
        _ => DateTime(d.year, d.month + 1),
      };
    }
    final inc = <DateTime, int>{}, out = <DateTime, int>{};
    for (final t in money) {
      final k = _bucketOf(t.day);
      (t.income ? inc : out)[k] = ((t.income ? inc : out)[k] ?? 0) + t.amount;
    }
    return [for (final s in starts) (start: s, inc: inc[s] ?? 0, out: out[s] ?? 0)];
  }();

  /// Spending per day, for the calendar heat map.
  late final Map<DateTime, int> daily = () {
    final m = <DateTime, int>{};
    for (final t in money.where((t) => !t.income)) {
      m[t.day] = (m[t.day] ?? 0) + t.amount;
    }
    return m;
  }();

  /// Spending per weekday, Monday first.
  late final List<int> weekday = () {
    final w = List.filled(7, 0);
    for (final t in money.where((t) => !t.income)) {
      w[t.day.weekday - 1] += t.amount;
    }
    return w;
  }();

  late final List<Merchant> topMerchants = () {
    final m = <String, (String, int, int)>{};
    for (final t in money.where((t) => !t.income && (t.merchant ?? '').trim().isNotEmpty)) {
      final k = t.merchant!.trim().toLowerCase();
      final o = m[k];
      m[k] = (o?.$1 ?? t.merchant!.trim(), (o?.$2 ?? 0) + t.amount, (o?.$3 ?? 0) + 1);
    }
    final l = [for (final v in m.values) (name: v.$1, total: v.$2, count: v.$3)]
      ..sort((a, b) => b.total.compareTo(a.total));
    return l.take(5).toList();
  }();

  late final List<Txn> biggest = ([
    ...money.where((t) => !t.income),
  ]..sort((a, b) => b.amount.compareTo(a.amount))).take(5).toList();

  /// Needs, wants, and spending not marked either.
  late final ({int need, int want, int unknown}) needWant = () {
    var n = 0, w = 0, u = 0;
    for (final t in money.where((t) => !t.income)) {
      t.need == true
          ? n += t.amount
          : t.need == false
          ? w += t.amount
          : u += t.amount;
    }
    return (need: n, want: w, unknown: u);
  }();

  /// Payments to the same merchant in at least two different months, each within 10% of their middle amount: bills
  /// and subscriptions. Over every record, not just the period.
  late final List<Recurring> recurring = () {
    final by = <String, List<Txn>>{};
    for (final t in all.where((t) => !t.income && (t.merchant ?? '').trim().isNotEmpty)) {
      by.putIfAbsent(t.merchant!.trim().toLowerCase(), () => []).add(t);
    }
    final out = <Recurring>[];
    for (final l in by.values) {
      final months = {for (final t in l) '${t.day.year}-${t.day.month}'};
      if (months.length < 2) continue;
      final amounts = [for (final t in l) t.amount]..sort();
      final mid = amounts[amounts.length ~/ 2];
      if (amounts.every((a) => (a - mid).abs() <= mid * 0.1)) {
        l.sort((a, b) => b.at.compareTo(a.at));
        out.add((merchant: l.first.merchant!.trim(), cat: l.first.cat, amount: mid, months: months.length));
      }
    }
    return out..sort((a, b) => b.amount.compareTo(a.amount));
  }();

  /// Each budget for the period: a month's budget as is for a month, else scaled to the period's days.
  late final List<BudgetUse> budgets = () {
    final monthly = filter.period == Period.month || filter.period == Period.lastMonth;
    final f = monthly ? 1.0 : filter.days(now) / 30.44;
    return [
      for (final e in budgetsMonthly.entries)
        (cat: e.key, budget: (e.value * f).round(), spent: spendingByCat[e.key] ?? 0),
    ]..sort((a, b) => (b.spent / (b.budget == 0 ? 1 : b.budget)).compareTo(a.spent / (a.budget == 0 ? 1 : a.budget)));
  }();

  /// A category's usual spending for a period this long: its average per day over the 90 days before the period.
  int usual(String cat) {
    final start = filter.range(now).$1;
    final from = start.subtract(const Duration(days: 90));
    var s = 0;
    for (final t in all.where((t) => !t.income && !t.day.isBefore(from) && t.day.isBefore(start))) {
      s += catSplit(t)[cat] ?? 0;
    }
    return (s / 90 * filter.days(now)).round();
  }

  late final List<Insight> insights = () {
    final out = <Insight>[];
    final small = money.where((t) => !t.income && t.amount < smallSpend).toList();
    if (small.length >= 5) {
      final total = small.fold(0, (s, t) => s + t.amount);
      out.add(
        Insight(
          InsightKind.leak,
          _l10n.financeInsightSmallTitle(small.length, _money(total)),
          _l10n.financeInsightSmallDetail(_money(smallSpend)),
        ),
      );
    }
    final subs = recurring.where((r) => r.cat == 'Langganan' || r.cat == 'Hiburan').toList(); // l10n-ignore: stored category key
    if (subs.isNotEmpty) {
      final total = subs.fold(0, (s, r) => s + r.amount);
      out.add(
        Insight(
          InsightKind.leak,
          _l10n.financeInsightSubsTitle(_money(total)),
          _l10n.financeInsightSubsDetail(subs.map((r) => r.merchant).join(', ')),
        ),
      );
    }
    for (final b in budgets.where((b) => b.budget > 0 && b.spent > b.budget)) {
      out.add(
        Insight(
          InsightKind.over,
          _l10n.financeInsightOverTitle(catLabelFor(_l10n, b.cat), _money(b.spent - b.budget)),
          _l10n.financeInsightOverDetail(_money(b.spent), _money(b.budget)),
        ),
      );
    }
    final over = {
      for (final b in budgets)
        if (b.spent > b.budget) b.cat,
    };
    for (final e in spendingByCat.entries.where((e) => !over.contains(e.key))) {
      final u = usual(e.key);
      if (u >= 50000 && e.value > u * 1.2) {
        out.add(
          Insight(
            InsightKind.over,
            _l10n.financeInsightUpTitle(catLabelFor(_l10n, e.key), ((e.value / u - 1) * 100).round()),
            _l10n.financeInsightUpDetail(_money(e.value), _money(u)),
          ),
        );
      }
    }
    final left = budgets.fold(0, (s, b) => s + (b.budget - b.spent).clamp(0, 1 << 52));
    if (left > 0) {
      out.add(
        Insight(
          InsightKind.maximize,
          _l10n.financeInsightBudgetLeftTitle(_money(left)),
          _l10n.financeInsightBudgetLeftDetail,
        ),
      );
    }
    final rate = savingsRate;
    if (rate != null && rate < 0.2) {
      out.add(
        Insight(
          InsightKind.maximize,
          _l10n.financeInsightSavingsShortTitle(_money(income * 0.2 - net)),
          _l10n.financeInsightSavingsShortDetail((rate * 100).round()),
        ),
      );
    } else if (rate != null) {
      out.add(
        Insight(
          InsightKind.maximize,
          _l10n.financeInsightSavingsGoodTitle((rate * 100).round()),
          _l10n.financeInsightSavingsGoodDetail,
        ),
      );
    }
    final nw = needWant;
    if (spending > 0 && nw.want / spending > 0.3) {
      out.add(
        Insight(
          InsightKind.maximize,
          _l10n.financeInsightWantsTitle((nw.want / spending * 100).round()),
          _l10n.financeInsightWantsDetail(_money(nw.want / 2)),
        ),
      );
    }
    return out;
  }();
}
