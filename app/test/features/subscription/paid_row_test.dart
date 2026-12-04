import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/paid_row.dart';

import 'subscribe_cubit_test.dart' show MockRepo;
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

void main() {
  late MockRepo repo;
  late ValueNotifier<Quota?> quota;
  late String opened;

  setUp(() {
    repo = MockRepo();
    quota = ValueNotifier(const Quota(active: true, percent: 0, tier: 'free', dailyLeft: 12));
    when(() => repo.last).thenReturn(quota);
    opened = '';
  });

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(
      RepositoryProvider<SubscriptionRepository>.value(
        value: repo,
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: Scaffold(
            body: PaidRow(
              icon: TablerIcons.plug,
              title: 'Integrasi',
              path: '/integrations',
              selected: false,
              open: (path) => opened = path,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a Free account sees the Pro badge and lands on the plans page', (t) async {
    await pump(t);
    expect(find.text('Pro'), findsOneWidget);
    await t.tap(find.text('Integrasi'));
    expect(opened, '/plan');
  });

  testWidgets('a paid account opens the page itself', (t) async {
    quota.value = const Quota(active: true, percent: 0, tier: 'max');
    await pump(t);
    expect(find.text('Pro'), findsNothing);
    await t.tap(find.text('Integrasi'));
    expect(opened, '/integrations');
  });
}