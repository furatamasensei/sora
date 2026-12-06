import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/integrations/data/connectors_repository.dart';
import 'package:sora/features/integrations/data/integrations_repository.dart';
import 'package:sora/features/integrations/view/connector_detail_page.dart';
import 'package:sora/features/integrations/view/integrations_page.dart';
import 'package:sora/features/integrations/view/widgets/connector_tile.dart';

import 'fake_marketplace.dart';
import 'fakes.dart';

/// The Integrasi page with the connectors section over [source]; the Google part still reads the fake server.
Future<FakeConnectorsSource> pumpConnectors(
  WidgetTester t, {
  required FakeConnectorsSource source,
  String at = '/integrations',
  Size size = const Size(360, 740),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
  final api = ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: FakeServer(allTools()));
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(
        path: '/integrations',
        builder: (_, _) => IntegrationsPage(canInstall: true, connectors: source),
        routes: [
          GoRoute(
            path: 'connectors/:id',
            builder: (_, s) => ConnectorDetailPage(id: s.pathParameters['id']!, source: source),
          ),
        ],
      ),
    ],
  );
  await t.pumpWidget(
    RepositoryProvider(
      create: (_) => IntegrationsRepository(api: api, google: FakeGoogle('server-auth-code')),
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
      ),
    ),
  );
  await t.pumpAndSettle();
  return source;
}

/// One connector of each group and state.
FakeConnectorsSource everyGroup() => FakeConnectorsSource()
  ..items = [
    connector('notion', name: 'Notion'),
    connector('figma', name: 'Figma', group: 'creative'),
    connector('spotify', name: 'Spotify', group: 'lifestyle'),
    connector(
      'github',
      name: 'GitHub',
      group: 'developer',
      state: ConnectorState.connected,
      account: 'sora-dev',
      tools: 4,
    ),
    connector('linear', name: 'Linear', group: 'developer', state: ConnectorState.error),
    connector(
      'custom_ab12',
      name: 'Serverku',
      group: 'custom',
      custom: true,
      url: 'https://mcp.contoh.dev',
      state: ConnectorState.reconnect,
    ),
  ];

void main() {
  testWidgets('connected apps are listed as installed, the rest by group, and no add-server tile', (t) async {
    // tall enough that every card is built (the list is lazy)
    await pumpConnectors(t, source: everyGroup(), size: const Size(360, 2600));

    expect(find.text('Terpasang'), findsNWidgets(2), reason: 'the Installed heading and the connected app chip');
    for (final group in ['Produktivitas', 'Kreatif', 'Gaya hidup']) {
      expect(find.text(group), findsWidgets, reason: group);
    }
    for (final name in ['Notion', 'Figma', 'Spotify', 'GitHub', 'Linear', 'Serverku']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    final installed = t.getTopLeft(find.text('Terpasang').first).dy;
    for (final name in ['GitHub', 'Linear', 'Serverku']) {
      expect(t.getTopLeft(find.text(name)).dy, greaterThan(installed), reason: '$name is installed');
      expect(t.getTopLeft(find.text(name)).dy, lessThan(t.getTopLeft(find.text('Produktivitas').first).dy));
    }
    expect(find.text('Perlu disambungkan ulang'), findsOneWidget);
    expect(find.text('Bermasalah'), findsOneWidget);
    expect(find.descendant(of: find.byType(ConnectorTile), matching: find.text('Pasang')), findsNWidgets(3));
    expect(find.text('Baca, cari, dan tulis halaman serta database di workspace-mu'), findsOneWidget, reason: 'what Notion does');
    expect(find.text('sora-dev'), findsOneWidget, reason: 'the account name when the app has no words for it');
    // a pasted server link could be anything: the app offers none
    expect(find.text('Tambah server MCP'), findsNothing);
    expect(t.takeException(), isNull, reason: 'no overflow at 360 dp');
  });

  testWidgets('groups follow the contract order', (t) async {
    final source = FakeConnectorsSource()
      ..items = [
        for (final (id, group) in [
          ('notion', 'productivity'),
          ('figma', 'creative'),
          ('spotify', 'lifestyle'),
          ('github', 'developer'),
          ('custom_ab12', 'custom'),
        ])
          connector(id, name: id, group: group, custom: group == 'custom'),
      ];
    await pumpConnectors(t, source: source, size: const Size(360, 2600));
    // the section label comes before its tiles, which may repeat the group name
    double y(String label) => t.getTopLeft(find.text(label).first).dy;
    expect(y('Produktivitas'), lessThan(y('Kreatif')));
    expect(y('Kreatif'), lessThan(y('Gaya hidup')));
    expect(y('Gaya hidup'), lessThan(y('Pengembang')));
    expect(y('Pengembang'), lessThan(y('Server sendiri')));
  });

  testWidgets('a wide window puts two connector cards in a row and keeps them readable', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion'), connector('slack', name: 'Slack')];
    await pumpConnectors(t, source: source, size: const Size(1280, 800));
    // the list is lazy: bring the Connectors section into view before its cards exist
    await t.scrollUntilVisible(find.text('Notion'), 300, scrollable: pluginsList);
    await t.pumpAndSettle();

    final tiles = find.byType(ConnectorTile);
    expect(tiles, findsNWidgets(2));
    expect(t.getSize(tiles.first).width, lessThanOrEqualTo(320), reason: 'half of the readable max width');
    expect(t.getTopLeft(tiles.at(0)).dy, t.getTopLeft(tiles.at(1)).dy, reason: 'side by side');
    expect(t.takeException(), isNull);
  });

  testWidgets('a list the server refused says so and can try again, keeping the Google tools', (t) async {
    final source = FakeConnectorsSource()
      ..items = [connector('notion', name: 'Notion')]
      ..listError = 'unreachable';
    await pumpConnectors(t, source: source, size: const Size(360, 1800));

    expect(find.text('Aplikasinya belum bisa dimuat.'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.text('Notion'), findsNothing);
    expect(find.text('Google Calendar'), findsOneWidget, reason: 'the Google part still loads');

    source.listError = null;
    await t.tap(find.text('Coba lagi'));
    await t.pumpAndSettle();
    expect(find.text('Notion'), findsOneWidget);
  });

  testWidgets('an empty catalog shows the empty state and no add-server tile', (t) async {
    await pumpConnectors(t, source: FakeConnectorsSource(), size: const Size(360, 1800));
    expect(find.text('Belum ada aplikasi lain'), findsOneWidget);
    expect(find.text('Tambah server MCP'), findsNothing);
  });

  testWidgets('tapping a connector opens its page', (t) async {
    await pumpConnectors(t, source: everyGroup(), size: const Size(360, 2600));
    await t.tap(find.text('Notion'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Notion'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Hubungkan'), findsOneWidget);
  });

  testWidgets('large text at 360 dp does not overflow', (t) async {
    await pumpConnectors(t, source: everyGroup(), scale: 1.6);
    await t.scrollUntilVisible(find.text('Spotify'), 300, scrollable: pluginsList);
    expect(find.text('Spotify'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
