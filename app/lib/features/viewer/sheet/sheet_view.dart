// One tab of a spreadsheet drawn by the app: pinned column letters and row numbers, the cells' formatted values,
// bold and fill colour, the file's tabs, and an inline edit that is saved to Google (specs/012 US4, FR-012/FR-013).
import 'dart:math' show max;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../../l10n/l10n.dart';
import '../../../l10n/server_errors.dart';
import '../viewer_cubit.dart';
import 'sheet_repository.dart';

class SheetView extends StatefulWidget {
  const SheetView({super.key, required this.file});
  final ViewerFile file;

  @override
  State<SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<SheetView> {
  final _edit = TextEditingController();
  SheetGrid? _grid;
  bool _loading = true;
  bool _saved = false;

  /// The server's error code when the tab could not be read (null = fine).
  String? _error;

  /// The cell being edited: (row, column), both 0-based over the data (headers excluded).
  (int, int)? _editing;

  @override
  void initState() {
    super.initState();
    _load(widget.file.tab);
  }

  @override
  void dispose() {
    _edit.dispose();
    super.dispose();
  }

  Future<void> _load([String? tab]) async {
    final repo = context.read<SheetRepository>();
    setState(() {
      _loading = true;
      _error = null;
      _editing = null;
    });
    final (grid, code) = await repo.grid(widget.file.id, tab: tab);
    if (!mounted) return;
    setState(() {
      _grid = grid;
      _error = grid == null ? code ?? '' : null;
      _loading = false;
    });
  }

  void _begin(int row, int column) {
    final g = _grid;
    if (g == null) return;
    final cell = g.rows[row][column];
    _edit.text = cell.value;
    setState(() {
      _editing = (row, column);
      _saved = false;
    });
  }

  Future<void> _save(int row, int column) async {
    final g = _grid;
    if (g == null) return;
    final l = context.l10n;
    final repo = context.read<SheetRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final cell = g.rows[row][column];
    final value = _edit.text;
    if (cell.formula != null) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.viewerFormulaTitle),
          content: Text(l.viewerFormulaBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.planCancel)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l.viewerReplaceFormula)),
          ],
        ),
      );
      if (!mounted) return;
      if (replace != true) {
        setState(() => _editing = null);
        return;
      }
    }
    final name = '${_letters(column)}${row + 1}';
    setState(() => _editing = null);
    final (saved, code) = await repo.setCell(widget.file.id, tab: g.tab, cell: name, value: value);
    if (!mounted) return;
    if (saved == null) {
      // the old value stays; the error is plain words
      messenger.showSnackBar(SnackBar(content: Text(serverErrorText(l, code ?? '') ?? l.viewerSaveFailed)));
      return;
    }
    setState(() {
      final line = [...g.rows[row]];
      line[column] = SheetCell(value: saved, bold: cell.bold, background: cell.background);
      final rows = [...g.rows]..[row] = line;
      _grid = SheetGrid(name: g.name, url: g.url, tabs: g.tabs, tab: g.tab, rows: rows);
      _saved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final g = _grid;
    if (g == null) {
      final l = context.l10n;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Icon(TablerIcons.cloudOff, size: 40, color: Theme.of(context).colorScheme.outline),
              Text(
                serverErrorText(l, _error ?? '') ?? l.viewerLoadFailed,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              TextButton(onPressed: () => _load(widget.file.tab), child: Text(l.integrationsRetry)),
            ],
          ),
        ),
      );
    }
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (g.tabs.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              spacing: 8,
              children: [
                for (final tab in g.tabs)
                  ChoiceChip(
                    label: Text(tab.title),
                    selected: tab.title == g.tab,
                    onSelected: (_) {
                      if (tab.title != g.tab) _load(tab.title);
                    },
                  ),
              ],
            ),
          ),
        if (_saved)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(TablerIcons.circleCheck, size: 16, color: Theme.of(context).colorScheme.primary),
                Text(l.viewerSaved, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
          ),
        Expanded(child: _gridView(context, g)),
      ],
    );
  }

  Widget _gridView(BuildContext context, SheetGrid g) {
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final rowHeight = max(34.0, 34 * scale);
    return TableView.builder(
      columnCount: g.columns + 1,
      rowCount: g.rows.length + 1,
      pinnedRowCount: 1,
      pinnedColumnCount: 1,
      columnBuilder: (i) => TableSpan(extent: FixedTableSpanExtent(i == 0 ? 44 : 108)),
      rowBuilder: (i) => TableSpan(extent: FixedTableSpanExtent(i == 0 ? max(30.0, 30 * scale) : rowHeight)),
      cellBuilder: (context, vicinity) =>
          TableViewCell(child: _cellAt(context, g, vicinity.row, vicinity.column, scheme, scale)),
    );
  }

  Widget _cellAt(BuildContext context, SheetGrid g, int row, int column, ColorScheme scheme, double scale) {
    final border = Border(
      right: BorderSide(color: scheme.outlineVariant, width: 0.5),
      bottom: BorderSide(color: scheme.outlineVariant, width: 0.5),
    );
    final header = row == 0 || column == 0;
    if (header) {
      final text = row == 0 && column == 0
          ? ''
          : row == 0
          ? _letters(column - 1)
          : '$row';
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, border: border),
        child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
      );
    }
    final r = row - 1, c = column - 1;
    if (r >= g.rows.length || c >= g.rows[r].length) {
      return Container(decoration: BoxDecoration(border: border));
    }
    final cell = g.rows[r][c];
    if (_editing == (r, c)) {
      return Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(border: border),
        child: TextField(
          key: const ValueKey('sheet-cell-edit'),
          controller: _edit,
          autofocus: true,
          textInputAction: TextInputAction.done,
          style: Theme.of(context).textTheme.bodySmall,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
          onSubmitted: (_) => _save(r, c),
          onTapOutside: (_) => setState(() => _editing = null),
        ),
      );
    }
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(fontWeight: cell.bold ? FontWeight.w700 : null, fontSize: cell.bold ? 12 : null);
    return InkWell(
      onTap: () => _begin(r, c),
      child: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: _color(cell.background), border: border),
        child: Text(cell.value, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  /// `#rrggbb` as a colour; null or unreadable = none.
  static Color? _color(String? hex) {
    if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
  }

  /// A 0-based column index as its letters: A, B, ..., Z, AA.
  static String _letters(int column) {
    var out = '';
    var n = column + 1;
    while (n > 0) {
      final m = (n - 1) % 26;
      out = String.fromCharCode(65 + m) + out;
      n = (n - 1) ~/ 26;
    }
    return out;
  }
}
