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

/// One cell: the formatted value, the formula behind it, bold, and its fill colour (`#rrggbb`).
class SheetCell {
  const SheetCell({this.value = '', this.formula, this.bold = false, this.background});

  factory SheetCell.fromJson(Map<String, dynamic> json) => SheetCell(
    value: '${json['v'] ?? ''}',
    formula: json['f'] as String?,
    bold: json['b'] == true,
    background: json['bg'] as String?,
  );

  final String value;
  final String? formula;
  final bool bold;
  final String? background;
}

class SheetGrid {
  const SheetGrid({required this.name, required this.url, required this.tabs, required this.tab, required this.rows});

  factory SheetGrid.fromJson(Map<String, dynamic> json) => SheetGrid(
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
  );

  final String name, url;

  /// The tab this grid belongs to.
  final String tab;
  final List<SheetTab> tabs;
  final List<List<SheetCell>> rows;

  /// The used range's width, at least one column.
  int get columns => rows.fold(1, (n, r) => r.length > n ? r.length : n);
}

abstract class SheetRepository {
  factory SheetRepository(ApiClient api) = _HttpSheetRepository;

  /// One tab's grid; `(null, code)` when it could not be read.
  Future<(SheetGrid?, String?)> grid(String id, {String? tab});

  /// Saves `cell` (`B7`); `(formatted value, code)`.
  Future<(String?, String?)> setCell(String id, {required String tab, required String cell, required String value});
}

class _HttpSheetRepository implements SheetRepository {
  _HttpSheetRepository(this._api);

  final ApiClient _api;

  @override
  Future<(SheetGrid?, String?)> grid(String id, {String? tab}) async {
    final query = tab == null ? '' : '?tab=${Uri.encodeQueryComponent(tab)}';
    final r = await _api.get('/integrations/sheets/$id/grid$query');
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
    final r = await _api.send('PUT', '/integrations/sheets/$id/cell', body: {'tab': tab, 'cell': cell, 'value': value});
    if (!r.ok || r.data is! Map) return (null, _code(r));
    return ('${(r.data as Map)['value'] ?? value}', null);
  }

  /// The server's plain error code, else '' (the screen's own fallback).
  static String _code(ApiResponse r) =>
      r.data is Map && (r.data as Map)['code'] is String ? (r.data as Map)['code'] as String : '';
}
