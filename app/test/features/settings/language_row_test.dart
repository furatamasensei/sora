import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/locale_cubit.dart';
import 'package:sora/features/settings/view/settings_page.dart';

void main() {
  testWidgets('the sheet lists the device and the four languages; a pick applies at once, the device clears it', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('language_row');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cubit = LocaleCubit(file: File('${dir.path}/locale'));
    addTearDown(cubit.close);

    await t.pumpWidget(
      BlocProvider<LocaleCubit>.value(
        value: cubit,
        child: BlocBuilder<LocaleCubit, Locale?>(
          builder: (context, locale) => MaterialApp(
            locale: locale,
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            home: const Scaffold(body: LanguageRow()),
          ),
        ),
      ),
    );
    expect(find.text('Bahasa'), findsOneWidget);

    await t.tap(find.byType(LanguageRow));
    await t.pumpAndSettle();
    expect(find.text('Bahasa HP'), findsNWidgets(2), reason: 'the row names the choice and the sheet offers it');
    for (final name in ['English (US)', '日本語', 'Português (Brasil)', 'Bahasa Indonesia']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }

    await t.tap(find.text('日本語'));
    await t.pumpAndSettle();
    expect(find.text('言語'), findsOneWidget);
    expect(find.text('Bahasa'), findsNothing);
    expect(cubit.state, const Locale('ja'));

    await t.tap(find.byType(LanguageRow));
    await t.pumpAndSettle();
    await t.tap(find.text('端末の言語'));
    await t.pumpAndSettle();
    expect(find.text('Bahasa'), findsOneWidget);
    expect(cubit.state, isNull);
  });
}
