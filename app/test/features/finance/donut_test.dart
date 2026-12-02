import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/finance/view/widgets/charts.dart';

void main() {
  testWidgets('touching the donut off its slices (the hole, or sliding past the edge) does not crash', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: const Scaffold(
          body: SingleChildScrollView(child: CategoryDonut({'Makan & Minum': 50000, 'Transportasi': 20000})),
        ),
      ),
    );
    final pie = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'PieChart');
    for (final from in [Offset.zero, const Offset(0, -70)]) {
      final g = await t.startGesture(t.getCenter(pie) + from);
      await t.pump();
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, -25));
        await t.pump();
      }
      await g.up();
      await t.pump();
      expect(t.takeException(), isNull);
    }
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
