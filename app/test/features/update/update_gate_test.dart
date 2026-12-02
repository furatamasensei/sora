import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/update/app_updater.dart';
import 'package:sora/features/update/update_gate.dart';

class FakeUpdater implements AppUpdater {
  bool newer = false, accept = false;
  Object? down;
  int updates = 0;
  Completer<bool>? hold;

  @override
  Future<bool> available() async {
    if (down != null) throw down!;
    return newer;
  }

  @override
  Future<bool> update() async {
    updates++;
    return hold?.future ?? accept;
  }
}

void main() {
  late FakeUpdater up;
  setUp(() => up = FakeUpdater());

  Future<void> show(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(home: UpdateGate(updater: up, child: const Text('app'))));
    await t.pumpAndSettle();
  }

  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  testWidgets('no newer version: the app shows, no update started', (t) async {
    await show(t);
    expect(find.text('app'), findsOneWidget);
    expect((up.updates, find.text('Perbarui sekarang').evaluate().isEmpty), (0, true));
  });

  testWidgets('Play unreachable: the app shows', (t) async {
    up.down = Exception('not installed from Play');
    await show(t);
    expect(find.text('app'), findsOneWidget);
    expect(find.text('Perbarui sekarang'), findsNothing);
  });

  testWidgets("a newer version starts Play's update at once", (t) async {
    up
      ..newer = true
      ..accept = true;
    await show(t);
    expect(up.updates, 1);
  });

  testWidgets('update denied: a blocking page whose button starts it again', (t) async {
    up.newer = true;
    await show(t);
    expect(find.text('Perbarui sekarang'), findsOneWidget);
    await t.tap(find.text('Perbarui sekarang'));
    await t.pumpAndSettle();
    expect(up.updates, 2);
  });

  testWidgets('back to the foreground re-checks', (t) async {
    up.newer = true;
    await show(t);
    up.newer = false;
    await resume(t);
    expect(find.text('Perbarui sekarang'), findsNothing);
    up.newer = true;
    await resume(t);
    expect(up.updates, 2);
  });

  testWidgets('a resume during an update starts no second one', (t) async {
    up
      ..newer = true
      ..hold = Completer<bool>();
    await t.pumpWidget(MaterialApp(home: UpdateGate(updater: up, child: const Text('app'))));
    await t.pump();
    await resume(t);
    expect(up.updates, 1);
    up.hold!.complete(true);
    await t.pumpAndSettle();
  });
}
