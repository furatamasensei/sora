import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/usage_row.dart';

import 'subscribe_cubit_test.dart' show MockRepo;

void main() {
  late MockRepo repo;
  late ValueNotifier<Quota?> quota;

  setUp(() {
    repo = MockRepo();
    quota = ValueNotifier(const Quota(active: true, percent: 40, tier: 'pro', bonus: 1));
    when(() => repo.last).thenReturn(quota);
  });

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(
      RepositoryProvider<SubscriptionRepository>.value(
        value: repo,
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: Scaffold(body: UsageRow(refresh: false)),
        ),
      ),
    );
  }

  testWidgets('a bonus holder sees the bigger allowance named under the bar', (t) async {
    quota.value = Quota(
      active: true,
      percent: 40,
      tier: 'pro',
      reset: DateTime(2027, 1, 1),
      bonus: 3,
    );
    await pump(t);
    expect(find.text('Bonus referral +150%'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
  });

  testWidgets('without a bonus nothing is added', (t) async {
    quota.value = Quota(
      active: true,
      percent: 40,
      tier: 'pro',
      reset: DateTime(2027, 1, 1),
    );
    await pump(t);
    expect(find.textContaining('Bonus referral'), findsNothing);
  });

  testWidgets('a Free account sees the bonus under its remaining messages', (t) async {
    quota.value = const Quota(active: true, percent: 0, tier: 'free', dailyLeft: 45, bonus: 1);
    await pump(t);
    expect(find.text('Bonus referral +50%'), findsOneWidget);
  });
}
