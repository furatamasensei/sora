import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/integrations/data/connectors_repository.dart';

import 'connectors_page_test.dart' show pumpConnectors;
import 'fakes.dart';

void main() {
  testWidgets('a connected app shows its account and actions, each marked reads or changes', (t) async {
    final notion = connector('notion', name: 'Notion', state: ConnectorState.connected, account: 'Tim Sora', tools: 2);
    final source = FakeConnectorsSource()
      ..items = [notion]
      ..details['notion'] = ConnectorDetail(
        connector: notion,
        actions: const [
          ConnectorAction(
            name: 'search',
            title: 'Cari halaman',
            description: 'Membaca halaman yang bisa diakses.',
            readOnly: true,
          ),
          ConnectorAction(name: 'create', title: 'Buat halaman', description: 'Menulis halaman baru.', readOnly: false),
        ],
      );
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    expect(find.widgetWithText(AppBar, 'Notion'), findsOneWidget);
    expect(find.text('Terhubung'), findsOneWidget);
    expect(find.text('Terhubung dengan Tim Sora'), findsOneWidget);
    expect(find.text('Yang bisa dilakukan Sora'), findsOneWidget);
    expect(find.text('Cari halaman'), findsOneWidget);
    expect(find.text('Buat halaman'), findsOneWidget);
    expect(find.text('Membaca'), findsOneWidget);
    expect(find.text('Mengubah'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Putuskan'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Hubungkan'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('an available app explains connecting, then turns connected after Hubungkan', (t) async {
    final source = FakeConnectorsSource()..items = [connector('notion', name: 'Notion')];
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    expect(find.text('Belum terhubung'), findsOneWidget);
    expect(find.text('Setelah dihubungkan, Sora bisa memakai aplikasi ini saat kamu memintanya.'), findsOneWidget);
    // a catalog app explains itself and what to ask instead of an empty actions note
    expect(find.text('Belum ada tindakan yang bisa dipakai. Hubungkan dulu untuk melihatnya.'), findsNothing);
    expect(find.textContaining('Workspace Notion-mu'), findsOneWidget);
    expect(find.text('Coba tanya Sora'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Hubungkan'));
    await t.pumpAndSettle();

    expect(source.calls, contains('connect notion'));
    expect(find.text('Terhubung'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Putuskan'), findsOneWidget);
  });

  testWidgets('an app whose access expired shows needs reconnecting and offers Hubungkan ulang', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion', state: ConnectorState.reconnect, account: 'Tim Sora')];
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    expect(find.text('Perlu disambungkan ulang'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Hubungkan ulang'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Putuskan'), findsOneWidget);
  });

  testWidgets('disconnecting asks first, then deletes the access and says so', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion', state: ConnectorState.connected, account: 'Tim Sora')];
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    await t.tap(find.widgetWithText(OutlinedButton, 'Putuskan'));
    await t.pumpAndSettle();
    expect(find.text('Putuskan Notion?'), findsOneWidget);
    expect(find.text('Sora langsung berhenti memakai Notion, dan akses yang tersimpan dihapus.'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Putuskan'));
    await t.pumpAndSettle();

    expect(source.calls, contains('disconnect notion'));
    expect(find.text('Notion sudah diputuskan.'), findsOneWidget);
    expect(find.text('Belum terhubung'), findsOneWidget);
  });

  testWidgets('cancelling the disconnect changes nothing', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion', state: ConnectorState.connected)];
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    await t.tap(find.widgetWithText(OutlinedButton, 'Putuskan'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Batal'));
    await t.pumpAndSettle();

    expect(source.calls, isNot(contains('disconnect notion')));
    expect(find.text('Terhubung'), findsOneWidget);
  });

  testWidgets('a refused connect says the reason in plain words under the buttons', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion')]
      ..connectError = 'unreachable';
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion', size: const Size(360, 1200));

    await t.tap(find.widgetWithText(FilledButton, 'Hubungkan'));
    await t.pumpAndSettle();
    expect(find.text('Servernya tidak menjawab. Coba lagi sebentar lagi.'), findsOneWidget);
  });

  testWidgets('when the app cannot be read the page says so and can try again', (t) async {
    final source = FakeConnectorsSource()..detailError = 'unreachable';
    await pumpConnectors(t, source: source, at: '/integrations/connectors/notion');

    expect(find.text('Aplikasinya belum bisa dimuat.'), findsOneWidget);
    source
      ..detailError = null
      ..items = [connector('notion', name: 'Notion')];
    await t.tap(find.text('Coba lagi'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Notion'), findsOneWidget);
  });

  testWidgets('a desktop window at large text does not overflow', (t) async {
    final notion = connector('notion', name: 'Notion', state: ConnectorState.connected, account: 'Tim Sora');
    final source = FakeConnectorsSource()
      ..items = [notion]
      ..details['notion'] = ConnectorDetail(
        connector: notion,
        actions: [
          for (var i = 0; i < 6; i++)
            ConnectorAction(
              name: 'tool_$i',
              title: 'Tindakan yang cukup panjang nomor $i',
              description: 'Penjelasan yang juga cukup panjang untuk menguji tata letak di layar lebar.',
              readOnly: i.isEven,
            ),
        ],
      );
    await pumpConnectors(
      t,
      source: source,
      at: '/integrations/connectors/notion',
      size: const Size(1280, 800),
      scale: 1.6,
    );

    expect(find.text('Yang bisa dilakukan Sora'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
