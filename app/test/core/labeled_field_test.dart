import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/core/widgets/labeled_field.dart';

void main() {
  testWidgets('the label sits above the field and stays while typing', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LabeledField(label: 'Toko', child: TextField())),
      ),
    );
    await t.enterText(find.byType(TextField), 'Warung');
    await t.pump();
    expect(find.text('Toko'), findsOneWidget);
    expect(t.getBottomLeft(find.text('Toko')).dy, lessThanOrEqualTo(t.getTopLeft(find.byType(TextField)).dy));
  });
}
