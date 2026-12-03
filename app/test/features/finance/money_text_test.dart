import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/finance/view/widgets/money.dart';

Future<void> pump(WidgetTester t, double width) => t.pumpWidget(
  MaterialApp(
    localizationsDelegates: flutterMaterialDelegates,
    supportedLocales: appLocales,
    locale: const Locale('id'),
    builder: (c, child) => withFlutterMaterial(c, child!),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        // the debts' totals sit under an IntrinsicHeight: the amount must size there too
        child: IntrinsicHeight(
          child: SizedBox(width: width, child: const MoneyText(1234567890, style: TextStyle(fontSize: 24))),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('an amount that fits is written out at its size', (t) async {
    await pump(t, 400);
    expect(t.renderObject<RenderMoneyText>(find.byType(MoneyText)).shown, 'Rp1.234.567.890');
    expect(t.takeException(), isNull);
  });

  testWidgets('a narrow spot shortens the amount instead of shrinking it', (t) async {
    await pump(t, 120);
    final r = t.renderObject<RenderMoneyText>(find.byType(MoneyText));
    expect(r.shown, isNot('Rp1.234.567.890'));
    expect(r.shown, startsWith('Rp1,'), reason: 'the short form, e.g. Rp1,23 M');
    expect(r.size.width, lessThanOrEqualTo(120));
    // never scaled down: as tall as the full amount at 24 px
    expect(r.size.height, r.getMaxIntrinsicHeight(double.infinity));
    expect(r.size.height, greaterThan(24));
    expect(find.bySemanticsLabel('Rp1.234.567.890'), findsOneWidget, reason: 'heard in full');
    expect(t.takeException(), isNull);
  });
}
