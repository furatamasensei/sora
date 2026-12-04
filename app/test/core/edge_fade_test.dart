import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/theme.dart';
import 'package:sora/core/widgets/edge_fade.dart';

void main() {
  double fade(WidgetTester t) {
    final material = t.widget<Material>(find.descendant(of: find.byType(AppBar), matching: find.byType(Material)).first);
    return (material.shape! as FadeBelow).opacity;
  }

  Future<void> pump(WidgetTester t, ScrollController c) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        appBar: const FadeAppBar(title: Text('Page')),
        body: ListView(controller: c, children: [for (var i = 0; i < 60; i++) SizedBox(height: 40, child: Text('$i'))]),
      ),
    ),
  );

  testWidgets('the bar fades content only once it is scrolled under, and not at offset 0', (t) async {
    final c = ScrollController();
    addTearDown(c.dispose);
    await pump(t, c);
    expect(fade(t), 0);

    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(fade(t), 1);

    await t.drag(find.byType(ListView), const Offset(0, 600));
    await t.pumpAndSettle();
    expect(c.offset, 0);
    expect(fade(t), 0);
  });

  testWidgets('an edge strip is clear until shown', (t) async {
    Future<double> opacity(bool shown) async {
      await t.pumpWidget(MaterialApp(home: Stack(children: [EdgeFade(top: true, shown: shown)])));
      await t.pumpAndSettle();
      return t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    }

    expect(await opacity(false), 0);
    expect(await opacity(true), 1);
  });
}
