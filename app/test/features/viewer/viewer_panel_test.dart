import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/viewer/sheet/sheet_repository.dart';
import 'package:sora/features/viewer/viewer_cubit.dart';
import 'package:sora/features/viewer/viewer_panel.dart';

import 'fake_sheets.dart';

const _file = ViewerFile(
  tool: 'sheets',
  id: 'abc',
  name: 'NGJ-TCR Mr Donny',
  url: 'https://docs.google.com/spreadsheets/d/abc',
  tab: 'Januari',
);

Widget _app(ViewerCubit viewer, Widget home) => RepositoryProvider<SheetRepository>.value(
  value: FakeSheets(sheetTabs()),
  child: BlocProvider.value(
    value: viewer,
    child: MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(body: home),
    ),
  ),
);

void main() {
  testWidgets('on a wide window the panel sits beside the chat, expands and closes', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final viewer = ViewerCubit()..open(_file);
    addTearDown(viewer.close);
    await t.pumpWidget(_app(viewer, ViewerHost(chat: const SizedBox.expand(key: ValueKey('chat')))));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat')), findsOneWidget);
    expect(find.byType(ViewerPanel), findsOneWidget);
    expect(t.getSize(find.byType(ViewerPanel)).width, closeTo(1280 * 0.45, 1));

    await t.tap(find.byTooltip('Perbesar'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat')), findsNothing);
    expect(t.getSize(find.byType(ViewerPanel)).width, 1280);

    await t.tap(find.byTooltip('Tutup'));
    await t.pumpAndSettle();
    expect(find.byType(ViewerPanel), findsNothing);
    expect(find.byKey(const ValueKey('chat')), findsOneWidget);
  });

  testWidgets('on a phone the panel is a page of its own', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final viewer = ViewerCubit();
    addTearDown(viewer.close);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push('/file', extra: _file),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/file',
          builder: (_, s) => ViewerPage(file: s.extra! as ViewerFile),
        ),
      ],
    );
    await t.pumpWidget(
      RepositoryProvider<SheetRepository>.value(
        value: FakeSheets(sheetTabs()),
        child: BlocProvider.value(
          value: viewer,
          child: MaterialApp.router(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            routerConfig: router,
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(ViewerPanel), findsOneWidget);
    expect(t.getSize(find.byType(ViewerPanel)).width, 360);
    expect(find.byTooltip('Perbesar'), findsNothing, reason: 'the page is already full screen');
  });
}
