import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/auth/data/auth_repository.dart';
import 'package:sora/features/auth/view/login_page.dart';
import 'package:sora/features/auth/view/qr_login_page.dart';

class MockAuth extends Mock implements AuthRepository {}

Future<void> _pump(WidgetTester t, Widget page, Size size, {double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final auth = MockAuth();
  when(() => auth.newLoginCode()).thenAnswer((_) async => ('K2', 's'));
  when(() => auth.pollLoginCode(any(), any())).thenAnswer((_) async => null);
  await t.pumpWidget(
    RepositoryProvider<AuthRepository>.value(
      value: auth,
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: page,
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('sign-in at 360 dp: everything fits and scrolls, no overflow', (t) async {
    await _pump(t, const LoginPage(), const Size(360, 740));
    expect(find.text('Masuk untuk mulai memakai Sora.'), findsOneWidget);
    expect(t.getSize(find.byType(CustomScrollView)).width, lessThanOrEqualTo(360));
    expect(t.takeException(), isNull);
  });

  testWidgets('sign-in at a large text size still fits', (t) async {
    await _pump(t, const LoginPage(), const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('sign-in on a desktop window: the card keeps a readable width', (t) async {
    await _pump(t, const LoginPage(), const Size(1280, 800));
    expect(t.getSize(find.byType(CustomScrollView)).width, 480);
    expect(t.takeException(), isNull);
  });

  testWidgets('QR sign-in on a desktop window: a centred 400 dp card', (t) async {
    await _pump(t, const QrLoginPage(), const Size(1280, 800));
    expect(find.text('Masuk dengan QR'), findsWidgets);
    expect(t.getSize(find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(ConstrainedBox)).first).width, 400); // the scroll view adds 2 x 32 padding
    expect(t.takeException(), isNull);
  });

  testWidgets('QR sign-in at 360 dp: no overflow', (t) async {
    await _pump(t, const QrLoginPage(), const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });
}
