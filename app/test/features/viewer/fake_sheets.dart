import 'package:sora/features/viewer/sheet/sheet_repository.dart';

/// A server stand-in: one grid per tab, and the cell edits it was asked to make.
class FakeSheets implements SheetRepository {
  FakeSheets(this.tabs);

  /// Tab title → the `GET /grid` body for it.
  final Map<String, Map<String, dynamic>> tabs;
  final edits = <(String, String, String)>[];
  String? lastTab;

  /// The code a cell edit fails with (null = it succeeds).
  String? failCode;

  /// The formatted value a successful edit returns.
  String saved = '99';

  @override
  Future<(SheetGrid?, String?)> grid(String id, {String? tab}) async {
    final title = tab ?? tabs.keys.first;
    lastTab = title;
    final body = tabs[title];
    return body == null ? (null, 'integration_file_unreachable') : (SheetGrid.fromJson(body), null);
  }

  @override
  Future<(String?, String?)> setCell(
    String id, {
    required String tab,
    required String cell,
    required String value,
  }) async {
    edits.add((tab, cell, value));
    return failCode == null ? (saved, null) : (null, failCode);
  }
}

/// A two-tab spreadsheet: Januari with a header row and two rows, Desember with its own first cell.
Map<String, Map<String, dynamic>> sheetTabs() => {
  'Januari': {
    'name': 'NGJ-TCR Mr Donny',
    'url': 'https://docs.google.com/spreadsheets/d/abc',
    'tab': 'Januari',
    'tabs': [
      {'id': '1', 'title': 'Januari', 'index': 0},
      {'id': '2', 'title': 'Desember', 'index': 1},
    ],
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
    'name': 'NGJ-TCR Mr Donny',
    'url': 'https://docs.google.com/spreadsheets/d/abc',
    'tab': 'Desember',
    'tabs': [
      {'id': '1', 'title': 'Januari', 'index': 0},
      {'id': '2', 'title': 'Desember', 'index': 1},
    ],
    'rows': [
      [
        {'v': 'Bulan'},
        {'v': 'Desember 2026'},
      ],
    ],
  },
};
