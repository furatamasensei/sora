// The tab's charts drawn in the app (fl_chart) from the grid's own values: bar, column, line, area and pie.
// A type the app does not draw, a range outside the loaded rows, or a value that is not a plain number becomes a
// named placeholder that opens the file in Google Sheets (specs/012 FR-020, T048).
import 'dart:math' show max;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import 'sheet_repository.dart';

/// What a chart's ranges hold: one label list and one number list per series; null when a range is outside the
/// loaded rows or a value cannot be read as a plain number (the chart is never guessed).
({List<String> labels, List<List<double>> series})? chartData(
  SheetChart chart,
  String tab,
  List<List<SheetCell>> rows,
) {
  if (chart.series.isEmpty) return null;
  final series = <List<double>>[];
  for (final range in chart.series) {
    final cells = _rangeCells(range, tab, rows);
    if (cells == null) return null;
    final numbers = <double>[];
    for (var i = chart.header; i < cells.length; i++) {
      final n = _number(cells[i].value);
      if (n == null) return null;
      numbers.add(n);
    }
    if (numbers.isEmpty) return null;
    series.add(numbers);
  }
  if (series.any((s) => s.length != series.first.length)) return null;
  final labels = <String>[];
  final domain = chart.domain;
  if (domain != null) {
    final cells = _rangeCells(domain, tab, rows);
    if (cells == null) return null;
    for (var i = chart.header; i < cells.length; i++) {
      labels.add(cells[i].value);
    }
  }
  return (labels: labels, series: series);
}

/// The cells of `'Tab'!B2:B10` on [tab]; null when it names another tab, is unreadable, or reaches past [rows].
List<SheetCell>? _rangeCells(
  String a1,
  String tab,
  List<List<SheetCell>> rows,
) {
  var s = a1.trim();
  final bang = s.lastIndexOf('!');
  if (bang >= 0) {
    final sheet = s
        .substring(0, bang)
        .replaceAll(RegExp(r'''["']'''), '')
        .trim();
    if (sheet.toLowerCase() != tab.toLowerCase()) return null;
    s = s.substring(bang + 1);
  }
  s = s.replaceAll(r'$', '');
  final m = RegExp(r'^([A-Za-z]+)(\d+)?(?::([A-Za-z]+)(\d+)?)?$').firstMatch(s);
  if (m == null) return null;
  final c1 = _column(m[1]!), c2 = m[3] == null ? c1 : _column(m[3]!);
  final r1 = int.tryParse(m[2] ?? '1') ?? 1;
  final r2 = m[4] != null
      ? int.parse(m[4]!)
      : (m[3] != null ? rows.length : r1);
  final out = <SheetCell>[];
  for (var r = r1; r <= r2; r++) {
    if (r < 1 || r > rows.length) return null;
    final line = rows[r - 1];
    for (var c = c1; c <= c2; c++) {
      if (c >= line.length) return null;
      out.add(line[c]);
    }
  }
  return out;
}

/// `A` → 0, `AA` → 26.
int _column(String letters) {
  var n = 0;
  for (final code in letters.toUpperCase().codeUnits) {
    n = n * 26 + (code - 64);
  }
  return n - 1;
}

/// A formatted value as a number, only when it is plain digits with `.`/`,` grouping.
double? chartNumber(String value) => _number(value);

double? _number(String value) {
  final t = value.trim().replaceAll(RegExp(r'[\s\u00a0]'), '');
  if (!RegExp(r'^-?\d[\d.,]*$').hasMatch(t)) return null;
  final dots = '.'.allMatches(t).length, commas = ','.allMatches(t).length;
  var s = t;
  if (dots > 0 && commas > 0) {
    final decimal = t.lastIndexOf('.') > t.lastIndexOf(',') ? '.' : ',';
    s = t.replaceAll(decimal == '.' ? ',' : '.', '').replaceAll(decimal, '.');
  } else if (dots + commas > 1) {
    s = t.replaceAll(
      RegExp('[.,]'),
      '',
    ); // shortcut: repeated separators are grouping, never decimals
  } else if (dots + commas == 1) {
    final at = t.lastIndexOf(RegExp('[.,]'));
    // shortcut: one separator and exactly three digits after it is grouping ("10.000", "1,500")
    s = t.length - at - 1 == 3
        ? t.replaceAll(RegExp('[.,]'), '')
        : t.replaceAll(',', '.');
  }
  return double.tryParse(s);
}

/// The current tab's charts above the grid: one card each, side by side.
class SheetCharts extends StatelessWidget {
  const SheetCharts({
    super.key,
    required this.charts,
    required this.tab,
    required this.rows,
    required this.url,
  });

  final List<SheetChart> charts;
  final String tab;
  final List<List<SheetCell>> rows;

  /// The file's link, for the placeholder's button.
  final String url;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 206,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      itemCount: charts.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, i) => SizedBox(
        width: 280,
        child: _ChartCard(chart: charts[i], tab: tab, rows: rows, url: url),
      ),
    ),
  );
}

/// One chart: its title above, the drawing or the placeholder below.
class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.chart,
    required this.tab,
    required this.rows,
    required this.url,
  });

  final SheetChart chart;
  final String tab;
  final List<List<SheetCell>> rows;
  final String url;

  static const _types = {'BAR', 'COLUMN', 'LINE', 'AREA', 'PIE'};

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final kind = chart.type.toUpperCase();
    final data = _types.contains(kind) ? chartData(chart, tab, rows) : null;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: t.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              chart.title.isEmpty ? chart.type : chart.title,
              style: t.textTheme.labelLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Expanded(
              child: data == null
                  ? _placeholder(context)
                  : _drawing(context, kind, data),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          chart.type,
          style: t.textTheme.labelSmall?.copyWith(
            color: t.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          context.l10n.viewerChartUnavailable,
          style: t.textTheme.bodySmall,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        TextButton.icon(
          onPressed: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          icon: const Icon(TablerIcons.externalLink, size: 16),
          label: Text(context.l10n.viewerOpenInSheets),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    );
  }

  Widget _drawing(
    BuildContext context,
    String kind,
    ({List<String> labels, List<List<double>> series}) data,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final colors = [
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.error,
    ];
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: scheme.onSurfaceVariant, fontSize: 9);
    final count = data.series.first.length;
    final titles = FlTitlesData(
      topTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      leftTitles: const AxisTitles(),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 16,
          getTitlesWidget: (v, meta) {
            final i = v.round();
            final label = i >= 0 && i < data.labels.length
                ? data.labels[i]
                : '';
            return SideTitleWidget(
              meta: meta,
              child: Text(label, style: style),
            );
          },
        ),
      ),
    );
    if (kind == 'PIE') {
      // shortcut: a pie draws its first series only; Google's pie uses one series too
      final values = data.series.first;
      return PieChart(
        PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: 12,
          sections: [
            for (var i = 0; i < values.length; i++)
              PieChartSectionData(
                value: values[i],
                color: colors[i % colors.length],
                radius: 32,
                title: i < data.labels.length ? data.labels[i] : '',
                titleStyle: TextStyle(fontSize: 9, color: scheme.onPrimary),
              ),
          ],
        ),
      );
    }
    if (kind == 'LINE' || kind == 'AREA') {
      return LineChart(
        LineChartData(
          borderData: FlBorderData(show: false),
          gridData: FlGridData(drawVerticalLine: false),
          titlesData: titles,
          lineBarsData: [
            for (var s = 0; s < data.series.length; s++)
              LineChartBarData(
                spots: [
                  for (var i = 0; i < count; i++)
                    FlSpot(i.toDouble(), data.series[s][i]),
                ],
                color: colors[s % colors.length],
                barWidth: 2,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: kind == 'AREA',
                  color: colors[s % colors.length].withValues(alpha: 0.18),
                ),
              ),
          ],
        ),
      );
    }
    // BAR and COLUMN both draw columns: fl_chart has no horizontal bars without a second, rotated axis.
    return BarChart(
      BarChartData(
        borderData: FlBorderData(show: false),
        gridData: FlGridData(drawVerticalLine: false),
        titlesData: titles,
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => scheme.inverseSurface,
            getTooltipItem: (group, _, rod, index) => BarTooltipItem(
              '${group.x < data.labels.length ? data.labels[group.x] : ''}\n${rod.toY}',
              TextStyle(color: scheme.onInverseSurface, fontSize: 11),
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < count; i++)
            BarChartGroupData(
              x: i,
              barsSpace: 2,
              barRods: [
                for (var s = 0; s < data.series.length; s++)
                  BarChartRodData(
                    toY: data.series[s][i],
                    color: colors[s % colors.length],
                    width: max(4, 26 / data.series.length),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(2),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
