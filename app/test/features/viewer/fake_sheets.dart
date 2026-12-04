import 'package:sora/features/viewer/sheet/sheet_repository.dart';

/// A server stand-in: one grid per tab, the pages it was asked for, and the cell edits it was asked to make.
class FakeSheets implements SheetRepository {
  FakeSheets(this.tabs);

  /// Tab title → the whole `GET /grid` body for it (every row; pages are cut from it here).
  final Map<String, Map<String, dynamic>> tabs;
  final edits = <(String, String, String)>[];

  /// `(tab, from)` of every grid read.
  final reads = <(String, int)>[];
  String? lastTab;

  /// The code a cell edit fails with (null = it succeeds).
  String? failCode;

  /// The formatted value a successful edit returns.
  String saved = '99';

  @override
  Future<(SheetGrid?, String?)> grid(
    String id, {
    String? tab,
    int from = 1,
    int rows = 200,
  }) async {
    final title = tab ?? tabs.keys.first;
    lastTab = title;
    reads.add((title, from));
    final body = tabs[title];
    if (body == null) return (null, 'integration_file_unreachable');
    final all = body['rows'] as List;
    return (
      SheetGrid.fromJson({
        ...body,
        'from': from,
        'rows': all.skip(from - 1).take(rows).toList(),
      }),
      null,
    );
  }

  @override
  Future<(String?, String?)> setCell(
    String id, {
    required String tab,
    required String cell,
    required String value,
  }) async {
    edits.add((tab, cell, value));
    if (failCode != null) return (null, failCode);
    _write(tabs[tab], cell, saved);
    return (saved, null);
  }

  /// Google's side of the edit: the cell holds the new value from then on, so a reload reads it back.
  void _write(Map<String, dynamic>? body, String cell, String value) {
    final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(cell);
    if (body == null || m == null) return;
    var col = 0;
    for (final c in m[1]!.codeUnits) {
      col = col * 26 + c - 64;
    }
    final rows = body['rows'] as List;
    final row = int.parse(m[2]!) - 1;
    if (row >= rows.length) return;
    final line = rows[row] as List;
    if (col - 1 < line.length) (line[col - 1] as Map)['v'] = value;
  }
}

/// One tab's body: [rows] with the tab's size, and the charts the server reports.
Map<String, dynamic> sheetBody({
  required List<List<Map<String, dynamic>>> rows,
  int? totalRows,
  int? cols,
  List<Map<String, dynamic>> charts = const [],
  String tab = 'Januari',
}) => {
  'name': 'Laporan Kas Rina',
  'url': 'https://docs.google.com/spreadsheets/d/abc',
  'tab': tab,
  'tabs': [
    {'id': '1', 'title': 'Januari', 'index': 0},
  ],
  'size': {
    'rows': totalRows ?? rows.length,
    'cols': cols ?? rows.fold<int>(0, (n, r) => r.length > n ? r.length : n),
  },
  'rows': rows,
  if (charts.isNotEmpty) 'charts': charts,
};

/// A two-tab spreadsheet: Januari with a header row and two rows, Desember with its own first cell.
Map<String, Map<String, dynamic>> sheetTabs() => {
  'Januari': {
    'name': 'Laporan Kas Rina',
    'url': 'https://docs.google.com/spreadsheets/d/abc',
    'tab': 'Januari',
    'tabs': [
      {'id': '1', 'title': 'Januari', 'index': 0},
      {'id': '2', 'title': 'Desember', 'index': 1},
    ],
    'size': {'rows': 3, 'cols': 2},
    'rows': [
      [
        {'v': 'Nama', 'b': true, 'bg': '#ff0000'},
        {'v': 'Jumlah', 'b': true},
      ],
      [
        {'v': 'Ani'},
        {'v': '10'},
      ],
      [
        {'v': 'Budi'},
        {'v': '20', 'f': '=SUM(B2:B2)'},
      ],
    ],
  },
  'Desember': {
    'name': 'Laporan Kas Rina',
    'url': 'https://docs.google.com/spreadsheets/d/abc',
    'tab': 'Desember',
    'tabs': [
      {'id': '1', 'title': 'Januari', 'index': 0},
      {'id': '2', 'title': 'Desember', 'index': 1},
    ],
    'size': {'rows': 1, 'cols': 2},
    'rows': [
      [
        {'v': 'Bulan'},
        {'v': 'Desember 2026'},
      ],
    ],
  },
};
