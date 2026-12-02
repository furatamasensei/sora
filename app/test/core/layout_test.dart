import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/layout/adaptive_sheet.dart';
import 'package:sora/core/layout/window_size.dart';

Widget host(Widget child, double width) => MediaQuery(
  data: MediaQueryData(size: Size(width, 800)),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('WindowSize: compact under 600, medium under 1024, expanded from 1024', (t) async {
    const cases = [(360.0, WindowSize.compact), (599.0, WindowSize.compact), (600.0, WindowSize.medium), (1023.0, WindowSize.medium), (1024.0, WindowSize.expanded), (1920.0, WindowSize.expanded)];
    for (final (width, want) in cases) {
      late WindowSize got;
      await t.pumpWidget(host(Builder(builder: (c) {
        got = WindowSize.of(c);
        return const SizedBox();
      }), width));
      expect(got, want, reason: '${width}dp');
    }
  });

  testWidgets('a phone opens a bottom sheet and Escape closes it', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showAdaptiveSheet<void>(c, builder: (_) => const SizedBox(height: 120, child: Text('isi'))),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('isi'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('isi'), findsNothing);
  });

  testWidgets('a wide window opens a dialog at most 560 wide, and Escape closes it', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showAdaptiveSheet<void>(
                c,
                builder: (_) => const SizedBox(width: double.infinity, height: 120, child: Text('isi')),
              ),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('isi'), findsOneWidget);
    // Dialog itself fills the screen (it aligns its card); the card is the Material under it
    expect(t.getSize(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first).width, 560);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('isi'), findsNothing);
  });
}
