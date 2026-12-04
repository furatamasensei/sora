import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/referral/data/referral_repository.dart';
import 'package:sora/features/referral/view/referral_page.dart';

import 'referral_cubit_test.dart' show MockReferralRepo;

void main() {
  Future<MockReferralRepo> pump(WidgetTester t, ReferralInfo? info, {ReferralInfo? answer}) async {
    final repo = MockReferralRepo(info, answer: answer);
    // a phone-sized screen: the friend's-code part sits below the invite card
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepositoryProvider<ReferralRepository>.value(
        value: repo,
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: const ReferralPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return repo;
  }

  testWidgets('the account sees its code and what it brought', (t) async {
    await pump(
      t,
      const ReferralInfo(code: 'ABC234', joined: 2, paid: 1, bonus: 1, canEnter: false, daysLeft: 0, friendCode: 'XYZ789'),
    );
    expect(find.text('ABC234'), findsOneWidget);
    // the counts under the card: friends joined, subscribed, this period's bonus
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Bergabung'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Berlangganan'), findsOneWidget);
    expect(find.text('+50%'), findsOneWidget);
    expect(find.text('Kode teman: XYZ789'), findsOneWidget);
  });

  testWidgets('a new account enters a code once and the field goes away', (t) async {
    const after = ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: false, daysLeft: 0, friendCode: 'XYZ789');
    await pump(
      t,
      const ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: true, daysLeft: 7),
      answer: after,
    );
    expect(find.text('Punya kode teman?'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'xyz789');
    await t.ensureVisible(find.text('Simpan')); // below the fold of the 800x600 test screen
    await t.pump();
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Kode tersimpan'), findsOneWidget);
    expect(find.text('Kode teman: XYZ789'), findsOneWidget);
    expect(find.text('Punya kode teman?'), findsNothing);
  });

  testWidgets('past the window the page says so and offers no field', (t) async {
    await pump(
      t,
      const ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: false, daysLeft: 0),
    );
    expect(find.text('Batas 7 hari untuk mengisi kode teman sudah lewat.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the invite message goes to the clipboard', (t) async {
    await pump(
      t,
      const ReferralInfo(code: 'ABC234', joined: 0, paid: 0, bonus: 0, canEnter: true, daysLeft: 7),
    );
    // the test binding has no clipboard: answer the platform channel and keep what was written
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.ensureVisible(find.text('Salin pesan undangan'));
    await t.pump();
    await t.tap(find.text('Salin pesan undangan'));
    await t.pumpAndSettle();
    expect(find.text('Disalin'), findsOneWidget);
    expect(copied, contains('ABC234'));
  });
}
