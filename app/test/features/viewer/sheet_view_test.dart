import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/viewer/sheet/sheet_charts.dart';
import 'package:sora/features/viewer/sheet/sheet_repository.dart';
import 'package:sora/features/viewer/sheet/sheet_view.dart';
import 'package:sora/features/viewer/viewer_cubit.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import 'fake_sheets.dart';

const _file = ViewerFile(
  tool: 'sheets',
  id: 'abc',
  name: 'NGJ-TCR Mr Donny',
  url: 'https://docs.google.com/spreadsheets/d/abc',
  tab: 'Januari',
);

Future<FakeSheets> show(WidgetTester t, {FakeSheets? fake}) async {
  final repo = fake ?? FakeSheets(sheetTabs());
  await t.pumpWidget(
    RepositoryProvider<SheetRepository>.value(
      value: repo,
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(body: SheetView(file: _file)),
      ),
    ),
  );
  await t.pumpAndSettle();
  return repo;
}

/// A wide surface, so columns far to the right are built.
void wide(WidgetTester t, {double width = 4000}) {
  t.view.physicalSize = Size(width, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('the grid shows its values, bold cells and the tab bar', (
    t,
  ) async {
    await show(t);
    expect(find.byType(TableView), findsOneWidget);
    for (final text in [
      'Nama',
      'Jumlah',
      'Ani',
      '10',
      'Budi',
      '20',
      'Januari',
      'Desember',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('a tab opens its own grid', (t) async {
    final repo = await show(t);
    await t.tap(find.text('Desember'));
    await t.pumpAndSettle();
    expect(repo.lastTab, 'Desember');
    expect(find.text('Desember 2026'), findsOneWidget);
    expect(find.text('Ani'), findsNothing);
  });

  testWidgets('a tab wider than Z shows its later columns, up to AA', (
    t,
  ) async {
    wide(t);
    final row = [
      for (var c = 0; c < 30; c++) {'v': 'sel-$c'},
    ];
    await show(
      t,
      fake: FakeSheets({
        'Januari': sheetBody(rows: [row]),
      }),
    );
    expect(
      find.text('sel-29'),
      findsOneWidget,
      reason: 'the last of the 30 columns is built',
    );
    expect(find.text('AA'), findsOneWidget, reason: 'column 27 is labelled AA');
  });

  testWidgets('scrolling near the end loads the next page', (t) async {
    final rows = [
      for (var i = 1; i <= 300; i++)
        [
          {'v': 'r$i'},
        ],
    ];
    final repo = await show(
      t,
      fake: FakeSheets({'Januari': sheetBody(rows: rows)}),
    );
    expect(repo.reads, [('Januari', 1)]);
    await t.drag(find.byType(TableView), const Offset(0, -10000));
    await t.pumpAndSettle();
    expect(repo.reads, [('Januari', 1), ('Januari', 201)]);
  });

  testWidgets(
    'text colour, italic, alignment and error cells follow the cell',
    (t) async {
      final cells = [
        [
          {'v': 'one', 'fg': '#ff0000', 'i': true},
          {'v': 'two', 'al': 'center'},
        ],
        [
          {'v': 'three', 'e': 'DIV_BY_ZERO'},
          {'v': 'four', 'al': 'right'},
        ],
      ];
      await show(t, fake: FakeSheets({'Januari': sheetBody(rows: cells)}));
      final one = t.widget<Text>(find.text('one'));
      expect(one.style?.color, const Color(0xffff0000));
      expect(one.style?.fontStyle, FontStyle.italic);
      expect(t.widget<Text>(find.text('two')).textAlign, TextAlign.center);
      expect(t.widget<Text>(find.text('four')).textAlign, TextAlign.right);
      final error = Theme.of(t.element(find.text('three'))).colorScheme.error;
      expect(t.widget<Text>(find.text('three')).style?.color, error);
    },
  );

  testWidgets(
    'a #REF! cell from IMPORTRANGE says access must be allowed once',
    (t) async {
      final cells = [
        [
          {
            'v': '#REF!',
            'e': 'REF',
            'f': '=IMPORTRANGE("https://docs.google.com/spreadsheets/d/xyz","Sheet1!A1:A2")',
          },
        ],
      ];
      await show(t, fake: FakeSheets({'Januari': sheetBody(rows: cells)}));
      expect(
        find.text(
          'Sheet ini membaca data dari file lain. Izinkan aksesnya sekali di Google Sheets.',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextButton, 'Buka di Google Sheets'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a plain #REF! without IMPORTRANGE shows no banner', (t) async {
    await show(
      t,
      fake: FakeSheets({
        'Januari': sheetBody(
          rows: [
            [
              {'v': '#REF!', 'e': 'REF', 'f': '=A1'},
            ],
          ],
        ),
      }),
    );
    expect(
      find.text(
        'Sheet ini membaca data dari file lain. Izinkan aksesnya sekali di Google Sheets.',
      ),
      findsNothing,
    );
  });

  testWidgets('editing a cell saves it and reloads the loaded page', (t) async {
    final repo = await show(t);
    await t.tap(find.text('10'));
    await t.pump();
    expect(find.byKey(const ValueKey('sheet-cell-edit')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '99');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(repo.edits, [('Januari', 'B2', '99')]);
    expect(repo.reads, [
      ('Januari', 1),
      ('Januari', 1),
    ], reason: 'the loaded page is read again');
    expect(find.text('99'), findsOneWidget);
    expect(find.text('Tersimpan'), findsOneWidget);
  });

  testWidgets('a failed save keeps the old value and says so plainly', (
    t,
  ) async {
    final repo = await show(t);
    repo.failCode = 'integration_file_unreachable';
    await t.tap(find.text('10'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '1');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('10'), findsOneWidget, reason: 'the old value stays');
    expect(
      find.text(
        'File itu tidak bisa dibuka. Periksa apakah akunmu masih punya akses.',
      ),
      findsOneWidget,
    );
    expect(repo.reads, [
      ('Januari', 1),
    ], reason: 'a failed save reloads nothing');
  });

  testWidgets('a formula is replaced only after the owner confirms', (t) async {
    final repo = await show(t);
    await t.tap(find.text('20'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '25');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Ganti formula?'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(repo.edits, isEmpty, reason: 'Batal changes nothing');
    expect(find.text('20'), findsOneWidget);

    await t.tap(find.text('20'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '25');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.tap(find.text('Ganti'));
    await t.pumpAndSettle();
    expect(repo.edits, [('Januari', 'B3', '25')]);
  });

  testWidgets('a column chart draws the values of its ranges', (t) async {
    final rows = [
      [
        {'v': 'Nama'},
        {'v': 'Jumlah'},
      ],
      [
        {'v': 'Ani'},
        {'v': '10'},
      ],
      [
        {'v': 'Budi'},
        {'v': '1.500'},
      ],
    ];
    final charts = [
      {
        'id': 'c1',
        'title': 'Penjualan',
        'type': 'COLUMN',
        'domain': "'Januari'!A2:A3",
        'series': ["'Januari'!B2:B3"],
      },
    ];
    await show(
      t,
      fake: FakeSheets({'Januari': sheetBody(rows: rows, charts: charts)}),
    );
    expect(find.text('Penjualan'), findsOneWidget);
    expect(t.widget<BarChart>(find.byType(BarChart)).data.barGroups.length, 2);
  });

  test('values are read only when they are plain numbers', () {
    expect(chartNumber('1.500'), 1500);
    expect(chartNumber('1,5'), 1.5);
    expect(chartNumber('12'), 12);
    expect(chartNumber('dua puluh'), isNull);
  });

  testWidgets(
    'a chart type the app does not draw becomes a named placeholder',
    (t) async {
      final rows = [
        [
          {'v': 'A'},
        ],
      ];
      final charts = [
        {'id': 'c1', 'title': 'Target', 'type': 'GAUGE'},
      ];
      await show(
        t,
        fake: FakeSheets({'Januari': sheetBody(rows: rows, charts: charts)}),
      );
      expect(find.text('Target'), findsOneWidget);
      expect(find.text('GAUGE'), findsOneWidget);
      expect(
        find.text('Chart ini belum bisa ditampilkan di sini.'),
        findsOneWidget,
      );
      expect(find.byType(BarChart), findsNothing);
      expect(
        find.widgetWithText(TextButton, 'Buka di Google Sheets'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a value that is not a plain number becomes the placeholder', (
    t,
  ) async {
    final rows = [
      [
        {'v': 'Nama'},
        {'v': 'Jumlah'},
      ],
      [
        {'v': 'Ani'},
        {'v': '10'},
      ],
      [
        {'v': 'Budi'},
        {'v': 'dua puluh'},
      ],
    ];
    final charts = [
      {
        'id': 'c1',
        'title': 'Penjualan',
        'type': 'LINE',
        'domain': "'Januari'!A2:A3",
        'series': ["'Januari'!B2:B3"],
      },
    ];
    await show(
      t,
      fake: FakeSheets({'Januari': sheetBody(rows: rows, charts: charts)}),
    );
    expect(find.byType(LineChart), findsNothing);
    expect(
      find.text('Chart ini belum bisa ditampilkan di sini.'),
      findsOneWidget,
    );
  });
}
