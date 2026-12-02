// package:flutter's Material is exactly what flutter_quill reads; tested on purpose.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/l10n/l10n.dart';

void main() {
  Future<void> pump(WidgetTester t, Locale device) async {
    t.platformDispatcher.localesTestValue = [device];
    addTearDown(() => t.platformDispatcher.localesTestValue = const [Locale('id')]);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        home: Builder(builder: (c) => Text(c.l10n.errorOffline)),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('an unsupported device language falls back to English (US)', (t) async {
    await pump(t, const Locale('de'));
    expect(find.text("You're offline. Check your connection and try again."), findsOneWidget);
  });

  testWidgets('a supported device language is used as is', (t) async {
    await pump(t, const Locale('ja'));
    expect(find.text('オフラインのようです。接続を確認して、もう一度お試しください。'), findsOneWidget);
  });

  testWidgets("material_ui's and package:flutter's Material localizations both resolve for flutter_quill", (t) async {
    late MaterialLocalizations fromMaterialUi;
    late fm.MaterialLocalizations fromFlutter;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        home: Builder(builder: (c) {
          fromMaterialUi = Localizations.of<MaterialLocalizations>(c, MaterialLocalizations)!;
          fromFlutter = Localizations.of<fm.MaterialLocalizations>(c, fm.MaterialLocalizations)!;
          return const SizedBox();
        }),
      ),
    );
    expect(fromMaterialUi, isNotNull);
    expect(fromFlutter, isNotNull);
  });
}
