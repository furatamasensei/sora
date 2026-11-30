// Draws a parsed OpenUI Lang block with the app's own widgets (theme colours, Material components). Unknown
// components, missing references and wrong arguments are left out quietly: the block may still be streaming.
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'openui_lang.dart';

/// What a tapped action asks of the chat: send a message to Sora, or open a link.
typedef OuAction = void Function(String kind, String value);

class OpenUiView extends StatefulWidget {
  const OpenUiView(this.source, {super.key, required this.onAction});
  final String source;
  final OuAction onAction;

  @override
  State<OpenUiView> createState() => _OpenUiViewState();
}

class _OpenUiViewState extends State<OpenUiView> {
  late OuProgram _p = parseOpenUi(widget.source);

  /// `$variables`: form fields and `@Set`.
  final _vars = <String, String>{};

  @override
  void didUpdateWidget(OpenUiView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) _p = parseOpenUi(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    final root = _p.root;
    if (root == null) return const SizedBox.shrink();
    return _node(_p.statements[root]) ?? const SizedBox.shrink();
  }

  // --- values ---

  OuValue? _v(OuValue? v) => v == null ? null : _p.resolve(v);

  OuValue? _arg(OuCall c, int i) => i < c.args.length ? _v(c.args[i]) : null;

  String? _str(OuCall c, int i) => switch (_arg(c, i)) {
    OuStr(:final v) => _fill(v),
    OuNum(:final v) => '$v',
    OuVar(:final name) => _vars[name] ?? '',
    _ => null,
  };

  double? _num(OuCall c, int i) => switch (_arg(c, i)) {
    OuNum(:final v) => v.toDouble(),
    OuStr(:final v) => double.tryParse(v),
    _ => null,
  };

  List<OuValue> _list(OuCall c, int i) => switch (_arg(c, i)) {
    OuList(:final items) => [for (final x in items) ?_v(x)],
    _ => const [],
  };

  List<String> _strings(OuCall c, int i) => [
    for (final x in _list(c, i))
      if (x is OuStr) _fill(x.v) else if (x is OuNum) '${x.v}',
  ];

  List<double> _nums(OuCall c, int i) => [
    for (final x in _list(c, i))
      if (x is OuNum) x.v.toDouble(),
  ];

  /// `$name` in a text becomes that field's value.
  String _fill(String s) => s.replaceAllMapped(RegExp(r'\$([A-Za-z_][A-Za-z0-9_]*)'), (m) => _vars[m[1]] ?? m[0]!);

  List<Widget> _kids(OuCall c, int i) => [for (final x in _list(c, i)) ?_node(x)];

  // --- actions ---

  void _run(OuValue? a) {
    final v = _v(a);
    if (v is OuList) {
      for (final x in v.items) {
        _run(x);
      }
      return;
    }
    if (v is! OuCall) return;
    switch (v.name) {
      case 'ToAssistant':
        final m = _str(v, 0);
        if (m != null && m.trim().isNotEmpty) widget.onAction('send', m);
      case 'OpenUrl':
        final u = _str(v, 0);
        if (u != null && (u.startsWith('https://') || u.startsWith('http://'))) widget.onAction('url', u);
      case 'Set':
        if (_arg(v, 0) case OuVar(:final name)) setState(() => _vars[name] = _str(v, 1) ?? '');
      case 'Action':
        _run(_arg(v, 0));
    }
  }

  // --- components ---

  Widget? _node(OuValue? raw) {
    final v = _v(raw);
    if (v is OuStr) return Text(_fill(v.v));
    if (v is! OuCall || v.action) return null;
    final t = Theme.of(context);
    final c = v;
    switch (c.name) {
      case 'Stack':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: _kids(c, 0));
      case 'Row':
        return Wrap(spacing: 12, runSpacing: 12, children: _kids(c, 0));
      case 'Carousel':
        // cards side by side, scrolled sideways; the row's tallest card sets the height of all
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [for (final k in _kids(c, 0)) SizedBox(width: 260, child: k)],
            ),
          ),
        );
      case 'Card':
        final title = _str(c, 0), sub = _str(c, 2), image = _str(c, 3);
        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (image != null) _photo(image, height: 160, radius: 0),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (title != null) Text(title, style: t.textTheme.titleMedium),
                    if (sub != null)
                      Text(sub, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ..._kids(c, 1),
                  ],
                ),
              ),
            ],
          ),
        );
      case 'Image':
        final url = _str(c, 0), caption = _str(c, 1);
        if (url == null) return null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            _photo(url, height: 180),
            if (caption != null)
              Text(caption, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        );
      case 'Text':
        final s = _str(c, 0);
        if (s == null) return null;
        return Text(
          s,
          style: switch (_str(c, 1)) {
            'title' => t.textTheme.titleMedium,
            'muted' => t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            _ => t.textTheme.bodyMedium,
          },
        );
      case 'List':
        return Column(children: _kids(c, 0));
      case 'ListItem':
        final title = _str(c, 0);
        if (title == null) return null;
        final sub = _str(c, 1), trailing = _str(c, 2), icon = _icons[_str(c, 3)];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: icon == null ? null : Icon(icon, size: 20),
          title: Text(title),
          subtitle: sub == null ? null : Text(sub),
          trailing: trailing == null ? null : Text(trailing, style: t.textTheme.labelLarge),
        );
      case 'Table':
        final head = _strings(c, 0);
        final rows = [
          for (final r in _list(c, 1))
            if (r is OuList) [for (final x in r.items) _cell(x)],
        ];
        if (head.isEmpty) return null;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 40,
            columns: [for (final h in head) DataColumn(label: Text(h))],
            rows: [
              for (final r in rows)
                DataRow(cells: [for (var i = 0; i < head.length; i++) DataCell(Text(i < r.length ? r[i] : ''))]),
            ],
          ),
        );
      case 'Stat':
        final label = _str(c, 0), value = _str(c, 1), note = _str(c, 2);
        if (label == null || value == null) return null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            Text(value, style: t.textTheme.headlineSmall),
            if (note != null) Text(note, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        );
      case 'Progress':
        final label = _str(c, 0), value = _num(c, 1), note = _str(c, 2);
        if (label == null || value == null) return null;
        final over = value > 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: t.textTheme.bodyMedium)),
                if (note != null)
                  Text(note, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
            LinearProgressIndicator(
              value: value.clamp(0, 1).toDouble(),
              borderRadius: BorderRadius.circular(4),
              color: over ? t.colorScheme.error : null,
            ),
          ],
        );
      case 'BarChart' || 'LineChart' || 'PieChart':
        return _chart(c);
      case 'Button':
        final label = _str(c, 0);
        if (label == null) return null;
        return FilledButton.tonal(onPressed: () => _run(_arg(c, 1)), child: Text(label));
      case 'Buttons':
        return Wrap(spacing: 8, runSpacing: 8, children: _kids(c, 0));
      case 'Chips':
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in _strings(c, 0)) ActionChip(label: Text(o), onPressed: () => widget.onAction('send', o)),
          ],
        );
      case 'Form':
        final fields = _kids(c, 0), submit = _node(_arg(c, 1));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [...fields, ?submit]);
      case 'Input':
        final name = _str(c, 0), label = _str(c, 1);
        if (name == null || label == null) return null;
        return TextField(
          decoration: InputDecoration(labelText: label, hintText: _str(c, 2), border: const OutlineInputBorder()),
          onChanged: (s) => _vars[name] = s,
        );
      case 'Select':
        final name = _str(c, 0), label = _str(c, 1), options = _strings(c, 2);
        if (name == null || label == null || options.isEmpty) return null;
        return DropdownMenu<String>(
          label: Text(label),
          expandedInsets: EdgeInsets.zero,
          dropdownMenuEntries: [for (final o in options) DropdownMenuEntry(value: o, label: o)],
          onSelected: (o) => _vars[name] = o ?? '',
        );
    }
    return null;
  }

  /// A photo from the web (https only); nothing when it cannot load. A `#oleh=` fragment (Google Places) names the
  /// photo's author, shown on it: Google requires the credit whenever its photos are shown.
  Widget _photo(String url, {required double height, double radius = 12}) {
    if (!url.startsWith('https://')) return const SizedBox.shrink();
    final hash = url.indexOf('#oleh=');
    final src = hash < 0 ? url : url.substring(0, hash);
    final author = hash < 0 ? null : Uri.decodeComponent(url.substring(hash + 6));
    final t = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: [
          Image.network(
            src,
            height: height,
            width: double.infinity,
            fit: BoxFit.cover,
            cacheHeight: (height * 3).round(),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          if (author != null)
            Positioned(
              left: 8,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text('Foto: $author', style: t.textTheme.labelSmall?.copyWith(color: Colors.white)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _cell(OuValue x) => switch (_v(x)) {
    OuStr(:final v) => _fill(v),
    OuNum(:final v) => '$v',
    OuBool(:final v) => v ? 'ya' : 'tidak',
    _ => '',
  };

  Widget? _chart(OuCall c) {
    final labels = _strings(c, 0), values = _nums(c, 1), title = _str(c, 2);
    final n = labels.length < values.length ? labels.length : values.length;
    if (n == 0) return null;
    final t = Theme.of(context);
    final colors = [
      t.colorScheme.primary,
      t.colorScheme.tertiary,
      t.colorScheme.secondary,
      t.colorScheme.error,
      t.colorScheme.outline,
    ];
    final small = t.textTheme.labelSmall;
    final Widget chart = switch (c.name) {
      'PieChart' => PieChart(
        PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: 36,
          sections: [
            for (var i = 0; i < n; i++)
              PieChartSectionData(
                value: values[i],
                color: colors[i % colors.length],
                title: labels[i],
                radius: 56,
                titleStyle: small,
              ),
          ],
        ),
      ),
      'LineChart' => LineChart(
        LineChartData(
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: _titles(labels, small),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), values[i])],
              color: colors[0],
              barWidth: 3,
              isCurved: true,
            ),
          ],
        ),
      ),
      _ => BarChart(
        BarChartData(
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: _titles(labels, small),
          barGroups: [
            for (var i = 0; i < n; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(toY: values[i], color: colors[0], width: 18, borderRadius: BorderRadius.circular(4)),
                ],
              ),
          ],
        ),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (title != null) Text(title, style: t.textTheme.titleSmall),
        SizedBox(height: 180, child: chart),
      ],
    );
  }

  static FlTitlesData _titles(List<String> labels, TextStyle? style) => FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: const AxisTitles(),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        getTitlesWidget: (v, _) {
          final i = v.toInt();
          return i >= 0 && i < labels.length && v == i
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(labels[i], style: style),
                )
              : const SizedBox.shrink();
        },
      ),
    ),
  );

  static const _icons = {
    'wallet': TablerIcons.wallet,
    'calendar': TablerIcons.calendarEvent,
    'check': TablerIcons.circleCheck,
    'note': TablerIcons.notes,
    'cart': TablerIcons.shoppingCart,
    'food': TablerIcons.toolsKitchen2,
    'car': TablerIcons.car,
    'home': TablerIcons.home,
    'star': TablerIcons.star,
    'clock': TablerIcons.clock,
    'map': TablerIcons.mapPin,
    'info': TablerIcons.infoCircle,
  };
}
