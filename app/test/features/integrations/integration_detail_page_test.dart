import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';

import 'fake_marketplace.dart';
import 'integrations_page_test.dart' show pumpMarket;

void main() {
  testWidgets('a tool that is not installed explains what Sora can and never does, then installs with one scope', (t) async {
    final env = await pumpMarket(t, tools: allTools(), at: '/integrations/calendar');
    expect(find.text('Yang bisa dilakukan Sora'), findsOneWidget);
    expect(find.text('Melihat, menambah, mengubah dan menghapus acara di Google Calendar.'), findsOneWidget);
    expect(find.text('Yang tidak dilakukan Sora'), findsOneWidget);
    expect(find.text('Membuka hal lain di akun Google-mu: email, file dan nama orang tetap aman.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Pasang'), findsOneWidget);

    env.server.localOnly = 2;
    await t.tap(find.widgetWithText(FilledButton, 'Pasang'));
    await t.pumpAndSettle();

    expect(env.google.asked.single, [calendarScope, 'openid', 'email'], reason: 'the events permission and the account identity');
    expect(env.server.calls, contains('POST /integrations/calendar/install'));
    expect(find.text('Terpasang'), findsOneWidget);

    // the sync offer: the agenda holds events Google never got
    expect(find.text('Samakan agendamu dengan Google Calendar?'), findsOneWidget);
    expect(find.text('Soramu punya 2 acara yang belum ada di Google Calendar.'), findsOneWidget);
    await t.tap(find.text('Samakan'));
    await t.pumpAndSettle();
    expect(env.server.calls, contains('POST /agenda/sync'));
    expect(find.text('Selesai. 2 acara terkirim, 1 acara diterima.'), findsOneWidget);
  });

  testWidgets('no sync offer when every agenda event is already in Google', (t) async {
    final env = await pumpMarket(t, tools: allTools(), at: '/integrations/calendar');
    env.server.localOnly = 0;
    await t.tap(find.widgetWithText(FilledButton, 'Pasang'));
    await t.pumpAndSettle();
    expect(find.text('Samakan agendamu dengan Google Calendar?'), findsNothing);
    expect(env.server.calls, isNot(contains('POST /agenda/sync')));
  });

  testWidgets('on a computer the state is shown and installing is explained, never attempted', (t) async {
    final env = await pumpMarket(t, tools: allTools(), at: '/integrations/gmail', canInstall: false);
    expect(find.text('Pasang dari aplikasi HP'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Pasang'), findsNothing);
    expect(env.google.asked, isEmpty);
    expect(find.text('Sora bisa mengirim email atas namamu. Tidak bisa membaca emailmu.'), findsOneWidget);
    expect(find.text('Membaca, mencari atau meringkas emailmu.'), findsOneWidget);
  });

  testWidgets('a withdrawn grant shows needs reconnecting and offers reconnecting', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'calendar': true}, reconnect: {'calendar': 'reconnect'}, account: 'sora@gmail.com'), at: '/integrations/calendar');
    expect(find.text('Perlu disambungkan ulang'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sambungkan ulang'), findsOneWidget);
    expect(find.text('Terhubung dengan sora@gmail.com'), findsOneWidget);
  });

  testWidgets('uninstalling asks first, then removes the tool and goes back', (t) async {
    final env = await pumpMarket(t, tools: allTools(installed: {'gmail': true}, account: 'sora@gmail.com'), at: '/integrations/gmail');
    await t.tap(find.widgetWithText(OutlinedButton, 'Copot'));
    await t.pumpAndSettle();
    expect(find.text('Copot Gmail?'), findsOneWidget);
    expect(find.textContaining('Sora langsung berhenti memakai Gmail'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Copot'));
    await t.pumpAndSettle();
    expect(env.server.calls, contains('DELETE /integrations/gmail'));
    expect(env.server.tools['gmail']!['installed'], isFalse);
  });

  testWidgets('a failed uninstall shows the error and keeps the tool installed', (t) async {
    final env = await pumpMarket(t, tools: allTools(installed: {'gmail': true}, account: 'sora@gmail.com'), at: '/integrations/gmail');
    env.server.failRemove = true;
    await t.tap(find.widgetWithText(OutlinedButton, 'Copot'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Copot'));
    await t.pumpAndSettle();
    expect(env.server.calls, contains('DELETE /integrations/gmail'));
    expect(find.text('Google belum menjawab, jadi belum ada yang berubah. Coba lagi sebentar lagi.'), findsOneWidget);
    expect(find.text('Terhubung dengan sora@gmail.com'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Copot'), findsOneWidget);
  });

  testWidgets('large text on a tool page does not overflow', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'calendar': true}, account: 'sora@gmail.com'), at: '/integrations/calendar', scale: 1.6);
    expect(find.widgetWithText(AppBar, 'Google Calendar'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the two lists sit side by side on a wide window and stacked on a phone', (t) async {
    await pumpMarket(t, tools: allTools(), at: '/integrations/docs', size: const Size(1280, 800));
    final wideCan = t.getTopLeft(find.text('Yang bisa dilakukan Sora'));
    final wideNever = t.getTopLeft(find.text('Yang tidak dilakukan Sora'));
    expect(wideCan.dy, wideNever.dy, reason: 'side by side when there is width');
    expect(wideCan.dx, lessThan(wideNever.dx));
    expect(t.takeException(), isNull);

    await pumpMarket(t, tools: allTools(), at: '/integrations/docs', size: const Size(360, 1400));
    final tallCan = t.getTopLeft(find.text('Yang bisa dilakukan Sora'));
    final tallNever = t.getTopLeft(find.text('Yang tidak dilakukan Sora'));
    expect(tallNever.dy, greaterThan(tallCan.dy), reason: 'stacked on a phone');
    expect(t.takeException(), isNull);
  });

  testWidgets('the connected account and the sync action show on the Calendar page', (t) async {
    final env = await pumpMarket(t, tools: allTools(installed: {'calendar': true}, account: 'sora@gmail.com'), at: '/integrations/calendar');
    expect(find.text('Terhubung dengan sora@gmail.com'), findsOneWidget);
    await t.tap(find.text('Samakan sekarang'));
    await t.pumpAndSettle();
    expect(env.server.calls, contains('POST /agenda/sync'));
    expect(find.text('Selesai. 2 acara terkirim, 1 acara diterima.'), findsOneWidget);
  });

  testWidgets('an unknown tool id shows not found, not a spinner or Gmail', (t) async {
    await pumpMarket(t, tools: allTools(), at: '/integrations/xyz');
    expect(find.text('Yang kamu cari sudah nggak ada.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Gmail'), findsNothing);
  });
}
