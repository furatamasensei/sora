import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/locale_cubit.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';

import 'dart:io';

void main() {
  testWidgets('the engine texts follow a language picked at runtime, on any page', (t) async {
    final dir = Directory.systemTemp.createTempSync('engine_texts');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cubit = LocaleCubit(file: File('${dir.path}/locale'))..set('id');
    await t.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: BlocBuilder<LocaleCubit, Locale?>(
          builder: (context, locale) => MaterialApp(
            locale: locale,
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            home: const EngineTextsScope(child: SizedBox()),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(engineTexts.shellNewChat, 'Percakapan baru');
    cubit.set('en');
    await t.pumpAndSettle();
    expect(engineTexts.shellNewChat, 'New chat');
    cubit.set('ja');
    await t.pumpAndSettle();
    expect(engineTexts.shellNewChat, isNot('New chat'));
  });
}
