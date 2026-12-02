// The dashboard's pieces: stat tiles, charts (fl_chart) and tables, each in a titled card with an optional info tip.
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/categories.dart';
import '../../data/fin_stats.dart';
import 'money.dart';

/// A day the way the current language writes it: 2 Des / Dec 2 / 12月2日 / 2 de dez.
String dayLabel(BuildContext context, DateTime d) =>
    DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag()).format(d);

String _month(BuildContext context, DateTime d) =>
    DateFormat.MMM(Localizations.localeOf(context).toLanguageTag()).format(d);

/// An info icon; its explanation shows when tapped (technical notes stay out of the way).
class InfoTip extends StatelessWidget {
  const InfoTip(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    showDuration: const Duration(seconds: 6),
    margin: const EdgeInsets.symmetric(horizontal: 24),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Icon(TablerIcons.infoCircle, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// A titled dashboard card.
class DashCard extends StatelessWidget {
  const DashCard({super.key, required this.title, this.info, this.trailing, required this.child});
  final String title;
  final String? info;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      elevation: 0,
      color: t.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(title, style: t.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
                ),
                if (info != null) InfoTip(info!),
                const Spacer(),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// A headline number with its change against the period before.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.change, this.goodWhenUp = true, this.info});
  final String label;
  final String value;
  final double? change;
  final bool goodWhenUp;
  final String? info;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = change;
    final good = c == null || c == 0 ? null : (c > 0) == goodWhenUp;
    final tone = good == null
        ? t.colorScheme.onSurfaceVariant
        : good
        ? const Color(0xFF0CA30C)
        : t.colorScheme.error;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
      decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
              if (info != null) InfoTip(info!),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              if (c != null && c != 0)
                Icon(c > 0 ? TablerIcons.arrowUpRight : TablerIcons.arrowDownRight, size: 14, color: tone),
              Text(
                c == null ? '—' : '${(c.abs() * 100).round()}%',
                style: t.textTheme.labelSmall?.copyWith(color: tone),
              ),
              Flexible(
                child: Text(
                  ' ${context.l10n.financeVsPrevious}',
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Two legend entries: income and spending.
class _Legend extends StatelessWidget {
  const _Legend(this.items);
  final List<(Color, String)> items;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    children: [
      for (final (c, l) in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Text(l, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
    ],
  );
}

FlTitlesData _titles(BuildContext context, {required String Function(int) bottom, int every = 1, bool left = true}) {
  final style = Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: left,
        reservedSize: 40,
        getTitlesWidget: (v, meta) => v == meta.max || v == meta.min && v != 0
            ? const SizedBox()
            : SideTitleWidget(
                meta: meta,
                child: Text(context.moneyShort(v), style: style),
              ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 22,
        getTitlesWidget: (v, meta) {
          final i = v.round();
          if (i % every != 0) return const SizedBox();
          return SideTitleWidget(
            meta: meta,
            child: Text(bottom(i), style: style),
          );
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context) => FlGridData(
  drawVerticalLine: false,
  getDrawingHorizontalLine: (_) =>
      FlLine(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
);

/// Income and spending per day/week/month, side by side.
class CashflowChart extends StatelessWidget {
  const CashflowChart(this.stats, {super.key});
  final FinStats stats;

  String _label(BuildContext context, DateTime d) => switch (stats.bucketUnit) {
    'month' => _month(context, d),
    _ => DateFormat.Md(Localizations.localeOf(context).toLanguageTag()).format(d),
  };

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final s = stats.series;
    final rod = s.length > 20
        ? 4.0
        : s.length > 8
        ? 7.0
        : 12.0;
    final cIn = incomeColor(b), cOut = spendColor(b);
    final r = const BorderRadius.vertical(top: Radius.circular(4));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Legend([(cIn, context.l10n.financeIncome), (cOut, context.l10n.financeSpending)]),
        const SizedBox(height: 12),
        SizedBox(
          height: 180,
          child: BarChart(
            BarChartData(
              gridData: _grid(context),
              borderData: FlBorderData(show: false),
              titlesData: _titles(
                context,
                bottom: (i) => i < s.length ? _label(context, s[i].start) : '',
                every: math.max(1, (s.length / 6).ceil()),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
                  getTooltipItem: (g, _, rodData, i) => BarTooltipItem(
                    '${_label(context, s[g.x].start)}\n${i == 0 ? context.l10n.financeIncome : context.l10n.financeSpending} ${context.money(rodData.toY)}',
                    TextStyle(color: Theme.of(context).colorScheme.onInverseSurface, fontSize: 12),
                  ),
                ),
              ),
              barGroups: [
                for (final (i, x) in s.indexed)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 2,
                    barRods: [
                      BarChartRodData(toY: x.inc.toDouble(), color: cIn, width: rod, borderRadius: r),
                      BarChartRodData(toY: x.out.toDouble(), color: cOut, width: rod, borderRadius: r),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The running balance (income minus spending) through the period.
class BalanceLine extends StatelessWidget {
  const BalanceLine(this.stats, {super.key});
  final FinStats stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    var run = 0;
    final spots = [for (final (i, b) in stats.series.indexed) FlSpot(i.toDouble(), (run += b.inc - b.out).toDouble())];
    final s = stats.series;
    return SizedBox(
      height: 140,
      child: LineChart(
        LineChartData(
          gridData: _grid(context),
          borderData: FlBorderData(show: false),
          titlesData: _titles(
            context,
            bottom: (i) => i < s.length ? DateFormat.Md(Localizations.localeOf(context).toLanguageTag()).format(s[i].start) : '',
            every: math.max(1, (s.length / 6).ceil()),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => cs.inverseSurface,
              getTooltipItems: (spots) => [
                for (final p in spots)
                  LineTooltipItem(
                    '${dayLabel(context, s[p.x.round()].start)}\n${context.money(p.y)}',
                    TextStyle(color: cs.onInverseSurface, fontSize: 12),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: cs.primary,
              barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: cs.primary.withValues(alpha: 0.08)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Spending per category: a donut of the biggest five (the rest folded into "Lain-lain") and the full list beside it.
class CategoryDonut extends StatefulWidget {
  const CategoryDonut(this.byCat, {super.key, this.onTap});
  final Map<String, int> byCat;
  final void Function(String cat)? onTap;

  @override
  State<CategoryDonut> createState() => _CategoryDonutState();
}

class _CategoryDonutState extends State<CategoryDonut> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final total = widget.byCat.values.fold(0, (s, v) => s + v);
    final e = widget.byCat.entries.toList();
    final top = e.take(5).toList();
    final rest = e.skip(5).fold(0, (s, x) => s + x.value);
    final slices = [
      for (final x in top) (x.key, x.value, catColor(x.key)),
      if (rest > 0) (context.l10n.financeCatRest, rest, t.colorScheme.outline),
    ];
    final hit = _touched != null && _touched! < slices.length ? slices[_touched!] : null;
    return Column(
      children: [
        SizedBox(
          height: 180,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 58,
                  pieTouchData: PieTouchData(
                    touchCallback: (ev, r) {
                      final i = ev.isInterestedForInteractions ? r?.touchedSection?.touchedSectionIndex : null;
                      setState(() => _touched = i != null && i >= 0 ? i : null); // -1: the finger is off every slice
                    },
                  ),
                  sections: [
                    for (final (i, (_, v, c)) in slices.indexed)
                      PieChartSectionData(
                        value: v.toDouble(),
                        color: c,
                        radius: i == _touched ? 30 : 24,
                        showTitle: false,
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    hit?.$1 ?? context.l10n.financeHeaderTotal,
                    style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  Text(
                    context.moneyShort(hit?.$2 ?? total),
                    style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (hit != null) Text('${(hit.$2 / total * 100).round()}%', style: t.textTheme.labelSmall),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final x in e)
          InkWell(
            onTap: widget.onTap == null ? null : () => widget.onTap!(x.key),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(catIcon(x.key), size: 18, color: catColor(x.key)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(catLabel(context, x.key), style: t.textTheme.bodyMedium)),
                  Text(
                    '${(x.value / total * 100).round()}%',
                    style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 96,
                    child: Text(context.money(x.value), textAlign: TextAlign.right, style: t.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Each budget as a bar: used against the budget, red past it.
class BudgetBars extends StatelessWidget {
  const BudgetBars(this.budgets, {super.key});
  final List<BudgetUse> budgets;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      children: [
        for (final b in budgets)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(catIcon(b.cat), size: 16, color: catColor(b.cat)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(catLabel(context, b.cat), style: t.textTheme.bodyMedium)),
                    Text(
                      '${context.moneyShort(b.spent)} / ${context.moneyShort(b.budget)}',
                      style: t.textTheme.labelMedium?.copyWith(
                        color: b.spent > b.budget ? t.colorScheme.error : t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: b.budget == 0 ? 1 : (b.spent / b.budget).clamp(0, 1).toDouble(),
                    minHeight: 8,
                    backgroundColor: t.colorScheme.surfaceContainerHighest,
                    color: b.spent > b.budget
                        ? t.colorScheme.error
                        : b.spent > b.budget * 0.8
                        ? const Color(0xFFEDA100)
                        : catColor(b.cat),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Spending per day as a calendar of squares (one orange, darker = more), weeks as columns.
class SpendHeatmap extends StatelessWidget {
  const SpendHeatmap({super.key, required this.daily, required this.from, required this.to});
  final Map<DateTime, int> daily;
  final DateTime from, to;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final base = spendColor(t.brightness);
    final max = daily.values.fold(0, math.max);
    final start = from.subtract(Duration(days: from.weekday - 1));
    final weeks = (to.difference(start).inDays ~/ 7) + 1;
    final tag = Localizations.localeOf(context).toLanguageTag();
    final days = [for (var i = 0; i < 7; i++) DateFormat.E(tag).format(DateTime(2024, 1, i + 1)).substring(0, 1)];
    return LayoutBuilder(
      builder: (context, c) {
        final cell = math.min(22.0, (c.maxWidth - 20) / weeks - 3);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  for (final d in days)
                    SizedBox(
                      height: cell + 3,
                      width: 16,
                      child: Text(d, style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ),
                ],
              ),
              for (var w = 0; w < weeks; w++)
                Column(
                  children: [
                    for (var d = 0; d < 7; d++)
                      Builder(
                        builder: (context) {
                          final day = DateTime(start.year, start.month, start.day + w * 7 + d);
                          final out = day.isBefore(from) || day.isAfter(to);
                          final v = daily[day] ?? 0;
                          final color = out
                              ? Colors.transparent
                              : v == 0
                              ? t.colorScheme.surfaceContainerHighest
                              : Color.lerp(base.withValues(alpha: 0.25), base, math.sqrt(v / max))!;
                          return Tooltip(
                            message: out ? '' : '${dayLabel(context, day)}: ${context.money(v)}',
                            triggerMode: TooltipTriggerMode.tap,
                            child: Container(
                              width: cell,
                              height: cell,
                              margin: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                            ),
                          );
                        },
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Spending per weekday, Monday first.
class WeekdayBars extends StatelessWidget {
  const WeekdayBars(this.weekday, {super.key});
  final List<int> weekday;

  @override
  Widget build(BuildContext context) {
    final tag = Localizations.localeOf(context).toLanguageTag();
    final names = [for (var i = 0; i < 7; i++) DateFormat.E(tag).format(DateTime(2024, 1, i + 1))];
    final cs = Theme.of(context).colorScheme;
    final c = spendColor(Theme.of(context).brightness);
    return SizedBox(
      height: 150,
      child: BarChart(
        BarChartData(
          gridData: _grid(context),
          borderData: FlBorderData(show: false),
          titlesData: _titles(context, bottom: (i) => names[i.clamp(0, 6)]),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => cs.inverseSurface,
              getTooltipItem: (g, _, r, _) => BarTooltipItem(
                '${names[g.x]}\n${context.money(r.toY)}',
                TextStyle(color: cs.onInverseSurface, fontSize: 12),
              ),
            ),
          ),
          barGroups: [
            for (final (i, v) in weekday.indexed)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: v.toDouble(),
                    color: i >= 5 ? c : c.withValues(alpha: 0.6),
                    width: 18,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Needs against wants as one split bar, with the share of each.
class NeedWantBar extends StatelessWidget {
  const NeedWantBar(this.nw, {super.key});
  final ({int need, int want, int unknown}) nw;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final total = nw.need + nw.want + nw.unknown;
    final parts = [
      (nw.need, const Color(0xFF2A78D6), context.l10n.financeNeed),
      (nw.want, const Color(0xFFE87BA4), context.l10n.financeWant),
      (nw.unknown, t.colorScheme.outline, context.l10n.financeUnmarked),
    ].where((p) => p.$1 > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 14,
            child: Row(
              children: [
                for (final (i, p) in parts.indexed) ...[
                  if (i > 0) SizedBox(width: 2, child: ColoredBox(color: t.colorScheme.surfaceContainerLow)),
                  Expanded(
                    flex: math.max(1, (p.$1 / total * 1000).round()),
                    child: ColoredBox(color: p.$2),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (final p in parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: p.$2, borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(p.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium)),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${(p.$1 / total * 100).round()}%  ',
                      style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(context.money(p.$1), style: t.textTheme.bodyMedium)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A plain table: a header row and rows of cells; the first column takes the room left.
class MiniTable extends StatelessWidget {
  const MiniTable({super.key, required this.header, required this.rows, this.onTap});
  final List<String> header;
  final List<List<Widget>> rows;
  final void Function(int row)? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final head = t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    Widget line(List<Widget> cells) => Row(
      children: [
        for (final (i, c) in cells.indexed)
          i == 0
              ? Expanded(child: c)
              : Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: c),
                  ),
                ),
      ],
    );
    return Column(
      children: [
        line([
          for (final (i, h) in header.indexed)
            Text(h, style: head, textAlign: i == 0 ? TextAlign.left : TextAlign.right),
        ]),
        const Divider(height: 12),
        for (final (i, r) in rows.indexed)
          InkWell(
            onTap: onTap == null ? null : () => onTap!(i),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: line(r)),
          ),
      ],
    );
  }
}
