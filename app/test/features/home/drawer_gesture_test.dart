import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/home/view/home_page.dart';

const _screen = Key('layar');
const _menu = Key('menu');

/// The drawer on its own: the chat behind it needs the Rust engine, the drag rules do not.
Future<AdvancedDrawerController> pump(WidgetTester t) async {
  final drawer = AdvancedDrawerController();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SlidingDrawer(
          controller: drawer,
          drawer: const ColoredBox(key: _menu, color: Color(0xFF123456)),
          child: GestureDetector(
            key: _screen,
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: ListView.builder(itemCount: 40, itemBuilder: (_, i) => SizedBox(height: 48, child: Text('baris $i'))),
          ),
        ),
      ),
    ),
  );
  return drawer;
}

/// How far the open menu has moved the screen; the screen slides 0.78 of the width.
double shifted(WidgetTester t) => t.getTopLeft(find.byKey(_screen)).dx;

void main() {
  testWidgets('the closed menu never ticks (its live orb repainted off screen every frame)', (t) async {
    final drawer = await pump(t);
    bool ticks() => TickerMode.valuesOf(t.element(find.byKey(_menu, skipOffstage: false))).enabled;
    expect(ticks(), isFalse);
    drawer.showDrawer();
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(ticks(), isTrue, reason: 'it animates while it slides in');
    await t.pumpAndSettle();
    expect(ticks(), isTrue);
    drawer.hideDrawer();
    await t.pumpAndSettle();
    expect(ticks(), isFalse);
  });

  testWidgets('a small accidental drag leaves the menu closed', (t) async {
    final drawer = await pump(t);
    await t.drag(find.byKey(_screen), const Offset(60, 0));
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse);
    expect(shifted(t), 0);
  });

  testWidgets('a mostly vertical scroll never drags the menu', (t) async {
    final drawer = await pump(t);
    await t.drag(find.byKey(_screen), const Offset(10, 300));
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse);
  });

  testWidgets('the screen follows the finger 1:1 while dragging', (t) async {
    final drawer = await pump(t);
    final g = await t.startGesture(const Offset(60, 300));
    await g.moveBy(const Offset(30, 0)); // past the touch slop: the drag starts here, not at the touch
    await t.pump();
    await g.moveBy(const Offset(150, 0));
    await t.pump();
    expect(shifted(t), closeTo(150, 1));
    await g.up();
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse, reason: '150 of 624 px is short of halfway');
  });

  testWidgets('short of halfway closes back, past halfway opens', (t) async {
    final drawer = await pump(t);
    await t.drag(find.byKey(_screen), const Offset(200, 0));
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse, reason: '200 of 624 px');

    await t.drag(find.byKey(_screen), const Offset(420, 0));
    await t.pumpAndSettle();
    expect(drawer.value.visible, isTrue, reason: '420 of 624 px');
    expect(shifted(t), closeTo(624, 1), reason: 'settles fully open, no overshoot');
  });

  testWidgets('a short fling opens the menu', (t) async {
    final drawer = await pump(t);
    await t.fling(find.byKey(_screen), const Offset(120, 0), 1200);
    await t.pumpAndSettle();
    expect(drawer.value.visible, isTrue);
  });

  testWidgets('dragging back past halfway closes the open menu', (t) async {
    final drawer = await pump(t);
    await t.drag(find.byKey(_screen), const Offset(420, 0));
    await t.pumpAndSettle();
    // the screen now covers all but the menu's left edge, so the swipe starts on the shifted screen
    await t.dragFrom(const Offset(700, 300), const Offset(-420, 0));
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse);
  });

  testWidgets('a short fling back closes the open menu', (t) async {
    final drawer = await pump(t);
    await t.drag(find.byKey(_screen), const Offset(420, 0));
    await t.pumpAndSettle();
    await t.flingFrom(const Offset(700, 300), const Offset(-120, 0), 1200);
    await t.pumpAndSettle();
    expect(drawer.value.visible, isFalse);
  });
}
