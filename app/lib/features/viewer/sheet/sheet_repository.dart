// The viewer's spreadsheet data: one tab's grid and a cell edit. Server contract:
// specs/012-integration-chat-states/contracts/server-sheets.md.
import '../../../core/network/api_client.dart';

class SheetTab {
  const SheetTab({required this.id, required this.title, required this.index});

  factory SheetTab.fromJson(Map<String, dynamic> json) => SheetTab(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    index: (json['index'] as num?)?.toInt() ?? 0,
  );

  final String id, title;
  final int index;
}

/// One cell: the formatted value, the formula behind it, its look and, for an error cell, the error type.
class SheetCell {
  const SheetCell({
    this.value = '',
    this.formula,
    this.bold = false,
    this.background,
    this.foreground,
    this.italic = false,
    this.align,
    this.error,
    this.number,
  });

  factory SheetCell.fromJson(Map<String, dynamic> json) => SheetCell(
    value: '${json['v'] ?? ''}',
    formula: json['f'] as String?,
    bold: json['b'] == true,
    background: json['bg'] as String?,
    foreground: json['fg'] as String?,
    italic: json['i'] == true,
    align: json['al'] as String?,
    error: json['e'] as String?,
    number: (json['n'] as num?)?.toDouble(),
  );

  final String value;
  final String? formula;
  final bool bold;

  /// Fill and text colour, `#rrggbb`.
  final String? background, foreground;
  final bool italic;

  /// `center` or `right`; null = left.
  final String? align;

  /// The error type of an error cell (`REF`, `DIV_BY_ZERO`, ...); the shown value is in [value].
  final String? error;

  /// The exact number Google holds for the cell (null = not a number); charts use only this.
  final double? number;
}

/// One chart of a tab, as its spec describes it: a type, optional domain, series ranges and an anchor.
class SheetChart {
  const SheetChart({
    required this.id,
    required this.title,
    required this.type,
    this.domain,
    this.series = const [],
    this.anchor,
    this.width,
    this.height,
    this.header = 0,
  });

  factory SheetChart.fromJson(Map<String, dynamic> json) => SheetChart(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    type: '${json['type'] ?? ''}',
    domain: json['domain'] as String?,
    series: [
      for (final s in json['series'] as List? ?? const [])
        if (s is String) s,
    ],
    anchor: switch (json['anchor']) {
      final Map a when a['row'] is num && a['col'] is num => (
        row: (a['row'] as num).toInt(),
        col: (a['col'] as num).toInt(),
      ),
      _ => null,
    },
    width: (json['width'] as num?)?.toDouble(),
    height: (json['height'] as num?)?.toDouble(),
    header: (json['header'] as num?)?.toInt() ?? 0,
  );

  final String id, title, type;

  /// A range on this tab, e.g. `'Januari'!A2:A10`.
  final String? domain;
  final List<String> series;

  /// Where the chart sat in the sheet (0-based).
  final ({int row, int col})? anchor;
  final double? width, height;

  /// How many rows at the top of the ranges are names, not values.
  final int header;
}

class SheetGrid {
  const SheetGrid({
    required this.name,
    required this.url,
    required this.tabs,
    required this.tab,
    required this.rows,
    this.from = 1,
    this.totalRows = 0,
    this.totalCols = 0,
    this.charts = const [],
  });

  factory SheetGrid.fromJson(Map<String, dynamic> json) {
    final size = json['size'];
    return SheetGrid(
      name: '${json['name'] ?? ''}',
      url: '${json['url'] ?? ''}',
      tab: '${json['tab'] ?? ''}',
      tabs: [
        for (final t in json['tabs'] as List? ?? const [])
          if (t is Map<String, dynamic>) SheetTab.fromJson(t),
      ],
      rows: [
        for (final r in json['rows'] as List? ?? const [])
          [
            for (final c in r as List? ?? const [])
              if (c is Map<String, dynamic>) SheetCell.fromJson(c),
          ],
      ],
      from: (json['from'] as num?)?.toInt() ?? 1,
      totalRows: size is Map ? (size['rows'] as num?)?.toInt() ?? 0 : 0,
      totalCols: size is Map ? (size['cols'] as num?)?.toInt() ?? 0 : 0,
      charts: [
        for (final c in json['charts'] as List? ?? const [])
          if (c is Map<String, dynamic>) SheetChart.fromJson(c),
      ],
    );
  }

  final String name, url;

  /// The tab this grid belongs to.
  final String tab;
  final List<SheetTab> tabs;
  final List<List<SheetCell>> rows;

  /// The row number of [rows]' first row (1-based) and the tab's grid size (0 = the server did not say).
  final int from, totalRows, totalCols;
  final List<SheetChart> charts;

  /// The used range's width, at least one column.
  int get columns => rows.fold(
    totalCols > 0 ? totalCols : 1,
    (n, r) => r.length > n ? r.length : n,
  );

  /// Whether a loaded cell shows #REF! yet holds an IMPORTRANGE: Google asks for a one-time access grant there.
  bool get needsAccess => rows.any(
    (r) => r.any(
      (c) =>
          c.error == 'REF' &&
          (c.formula ?? '').toUpperCase().contains('IMPORTRANGE'),
    ),
  );

  SheetGrid withRows(List<List<SheetCell>> rows) => SheetGrid(
    name: name,
    url: url,
    tabs: tabs,
    tab: tab,
    rows: rows,
    from: from,
    totalRows: totalRows,
    totalCols: totalCols,
    charts: charts,
  );

  /// This grid with [page]'s rows appended (pages arrive in order).
  SheetGrid merge(SheetGrid page) {
    final rows = [...this.rows];
    final gap = page.from - (from + rows.length);
    for (var i = 0; i < gap; i++) {
      rows.add(const []);
    }
    rows.addAll(page.rows);
    return SheetGrid(
      name: page.name,
      url: page.url,
      tabs: page.tabs,
      tab: page.tab,
      rows: rows,
      from: from,
      totalRows: page.totalRows > 0 ? page.totalRows : totalRows,
      totalCols: page.totalCols > 0 ? page.totalCols : totalCols,
      charts: page.charts.isEmpty ? charts : page.charts,
    );
  }
}

abstract class SheetRepository {
  factory SheetRepository(ApiClient api) = _HttpSheetRepository;

  /// One page of a tab's grid; `(null, code)` when it could not be read.
  Future<(SheetGrid?, String?)> grid(
    String id, {
    String? tab,
    int from = 1,
    int rows = 200,
  });

  /// Saves `cell` (`B7`); `(formatted value, code)`.
  Future<(String?, String?)> setCell(
    String id, {
    required String tab,
    required String cell,
    required String value,
  });
}

class _HttpSheetRepository implements SheetRepository {
  _HttpSheetRepository(this._api);

  final ApiClient _api;

  @override
  Future<(SheetGrid?, String?)> grid(
    String id, {
    String? tab,
    int from = 1,
    int rows = 200,
  }) async {
    final query = Uri(
      queryParameters: {'tab': ?tab, 'rows': '$rows', 'from': '$from'},
    ).query;
    final r = await _api.get('/integrations/sheets/$id/grid?$query');
    if (!r.ok || r.data is! Map) return (null, _code(r));
    return (SheetGrid.fromJson((r.data as Map).cast<String, dynamic>()), null);
  }

  @override
  Future<(String?, String?)> setCell(
    String id, {
    required String tab,
    required String cell,
    required String value,
  }) async {
    final r = await _api.send(
      'PUT',
      '/integrations/sheets/$id/cell',
      body: {'tab': tab, 'cell': cell, 'value': value},
    );
    if (!r.ok || r.data is! Map) return (null, _code(r));
    return ('${(r.data as Map)['value'] ?? value}', null);
  }

  /// The server's plain error code, else '' (the screen's own fallback).
  static String _code(ApiResponse r) =>
      r.data is Map && (r.data as Map)['code'] is String
      ? (r.data as Map)['code'] as String
      : '';
}
