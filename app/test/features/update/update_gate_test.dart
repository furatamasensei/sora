import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/update/app_updater.dart';
import 'package:sora/features/update/play_updater_platform.dart';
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
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: UpdateGate(updater: up, child: const Text('app')),
      ),
    );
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
    expect(
      (up.updates, find.text('Perbarui sekarang').evaluate().isEmpty),
      (0, true),
    );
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

  testWidgets('update denied: a blocking page whose button starts it again', (
    t,
  ) async {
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
    await resume(t); // Play's screen closing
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
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: UpdateGate(updater: up, child: const Text('app')),
      ),
    );
    await t.pump();
    await resume(t);
    expect(up.updates, 1);
    up.hold!.complete(true);
    await t.pumpAndSettle();
  });
  testWidgets(
    "closing Play's update screen shows the page, not Play again at once",
    (t) async {
      up.newer = true;
      await show(t);
      await resume(t); // the resume Play's screen leaves behind as it closes
      expect(
        (up.updates, find.text('Perbarui sekarang').evaluate().length),
        (1, 1),
      );
    },
  );

  testWidgets('a screen reader reaches only the update page while blocked', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    up.newer = true;
    await show(t);
    expect(find.semantics.byLabel('app'), findsNothing);
    expect(find.semantics.byLabel('Ada versi baru Sora'), findsOne);
    handle.dispose();
  });

  testWidgets('back while blocked stays on the update page', (t) async {
    up.newer = true;
    // like the app: the router (and its back handling) is below the gate
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('first')),
        GoRoute(path: '/second', builder: (_, _) => const Text('second')),
      ],
    );
    await t.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        routerConfig: router,
        builder: (_, child) => UpdateGate(updater: up, child: child!),
      ),
    );
    unawaited(router.push('/second'));
    await t.pumpAndSettle();
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(find.text('second', skipOffstage: false), findsOneWidget);
  });

  testWidgets(
    'a Play check that never answers gives up, so the next one runs',
    (t) async {
      up.newer = true;
      final never = Completer<bool>();
      var asked = 0;
      final slow = _SlowUpdater(() {
        asked++;
        return asked == 1 ? never.future : Future.value(false);
      });
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: UpdateGate(updater: slow, child: const Text('app')),
        ),
      );
      await t.pump(const Duration(seconds: 31));
      await resume(t);
      expect(asked, 2);
    },
  );

  group('Play', () {
    const channel = MethodChannel('de.ffuf.in_app_update/methods');
    Future<bool> availableWhen(
      int availability, {
      bool immediate = true,
    }) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (c) async => {
              'updateAvailability': availability,
              'immediateAllowed': immediate,
              'flexibleAllowed': false,
              'installStatus': 0,
              'packageName': 'org.atomiklabs.sora',
              'updatePriority': 0,
            },
          );
      return const PlayUpdater().available();
    }

    test('a newer version that can be installed at once counts', () async {
      expect(await availableWhen(2), isTrue);
      expect(await availableWhen(2, immediate: false), isFalse);
      expect(await availableWhen(1), isFalse);
    });

    test('an update started before the app was closed is resumed', () async {
      expect(await availableWhen(3, immediate: false), isTrue);
    });
  });
}

class _SlowUpdater implements AppUpdater {
  _SlowUpdater(this._available);
  final Future<bool> Function() _available;
  @override
  Future<bool> available() => _available();
  @override
  Future<bool> update() async => false;
}
