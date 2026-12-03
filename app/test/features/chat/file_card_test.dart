import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/chat/view/widgets/file_card.dart';
import 'package:sora/features/viewer/sheet/sheet_repository.dart';
import 'package:sora/features/viewer/sheet/sheet_view.dart';
import 'package:sora/features/viewer/viewer_cubit.dart';
import 'package:sora/features/viewer/viewer_panel.dart';

import '../viewer/fake_sheets.dart';

String _block({bool withTab = true}) => jsonEncode({
  'tool': 'sheets',
  'id': 'abc',
  'name': 'NGJ-TCR Mr Donny',
  'url': 'https://docs.google.com/spreadsheets/d/abc',
  if (withTab) 'tab': 'Januari',
  'summary': ['Tab Desember 2026 dibuat dari November 2026'],
});

Widget _app(ViewerCubit viewer, Widget child) => RepositoryProvider<SheetRepository>.value(
  value: FakeSheets(sheetTabs()),
  child: BlocProvider.value(
    value: viewer,
    child: MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(body: child),
    ),
  ),
);

void main() {
  testWidgets('the summary lines and the file row are drawn', (t) async {
    final opened = <ViewerFile>[];
    await t.pumpWidget(_app(ViewerCubit(), FileCard(_block(), onOpen: opened.add)));
    expect(find.text('Tab Desember 2026 dibuat dari November 2026'), findsOneWidget);
    expect(find.text('NGJ-TCR Mr Donny'), findsOneWidget);
    expect(find.text('Januari'), findsOneWidget, reason: 'the tab it opens on');
  });

  testWidgets('tapping the file row opens the panel beside the chat on a wide window', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final viewer = ViewerCubit();
    addTearDown(viewer.close);
    await t.pumpWidget(
      _app(
        viewer,
        ViewerHost(
          chat: SingleChildScrollView(child: FileCard(_block(), onOpen: viewer.open)),
        ),
      ),
    );
    expect(find.byType(SheetView), findsNothing);

    await t.tap(find.text('NGJ-TCR Mr Donny'));
    await t.pumpAndSettle();
    expect(find.byType(SheetView), findsOneWidget);
    expect(find.text('Ani'), findsOneWidget, reason: 'the grid of the tab it opened');
  });

  testWidgets('a card that arrived live opens once on its own; a restored one waits for a tap', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final viewer = ViewerCubit();
    addTearDown(viewer.close);
    await t.pumpWidget(
      _app(
        viewer,
        ViewerHost(
          chat: SingleChildScrollView(child: FileCard(_block(), live: true, onOpen: viewer.open)),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(SheetView), findsOneWidget);

    final restored = ViewerCubit();
    addTearDown(restored.close);
    await t.pumpWidget(
      _app(
        restored,
        ViewerHost(
          chat: SingleChildScrollView(child: FileCard(_block(), onOpen: restored.open)),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(SheetView), findsNothing);
  });
}
