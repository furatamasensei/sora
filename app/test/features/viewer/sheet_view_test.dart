import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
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

void main() {
  testWidgets('the grid shows its values, bold cells and the tab bar', (t) async {
    await show(t);
    expect(find.byType(TableView), findsOneWidget);
    for (final text in ['Nama', 'Jumlah', 'Ani', '10', 'Budi', '20', 'Januari', 'Desember']) {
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

  testWidgets('editing a cell saves it and shows the returned value', (t) async {
    final repo = await show(t);
    await t.tap(find.text('10'));
    await t.pump();
    expect(find.byKey(const ValueKey('sheet-cell-edit')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '99');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(repo.edits, [('Januari', 'B2', '99')]);
    expect(find.text('99'), findsOneWidget);
    expect(find.text('Tersimpan'), findsOneWidget);
  });

  testWidgets('a failed save keeps the old value and says so plainly', (t) async {
    final repo = await show(t);
    repo.failCode = 'integration_file_unreachable';
    await t.tap(find.text('10'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('sheet-cell-edit')), '1');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('10'), findsOneWidget, reason: 'the old value stays');
    expect(find.text('File itu tidak bisa dibuka. Periksa apakah akunmu masih punya akses.'), findsOneWidget);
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
}
