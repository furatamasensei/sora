import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/integrations/data/integrations_repository.dart';
import 'package:sora/features/integrations/view/integration_detail_page.dart';
import 'package:sora/features/integrations/view/integrations_page.dart';
import 'package:sora/features/integrations/view/widgets/tool_tile.dart';

import 'fake_marketplace.dart';
import 'fakes.dart';

Future<({FakeServer server, FakeGoogle google})> pumpMarket(
  WidgetTester t, {
  required Map<String, Map<String, Object?>> tools,
  String at = '/integrations',
  Size size = const Size(360, 740),
  double scale = 1,
  bool canInstall = true,
  bool fail = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
  final server = FakeServer(tools)..fail = fail;
  final google = FakeGoogle('server-auth-code');
  // the Connectors part of the page, which the app provides above the tree
  final connectors = FakeConnectorsSource();
  final api = ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(
        path: '/integrations',
        builder: (_, _) => IntegrationsPage(canInstall: canInstall, connectors: connectors),
        routes: [GoRoute(path: ':id', builder: (_, s) => IntegrationDetailPage(toolId: s.pathParameters['id']!, canInstall: canInstall))],
      ),
    ],
  );
  await t.pumpWidget(
    RepositoryProvider(
      create: (_) => IntegrationsRepository(api: api, google: google),
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (server: server, google: google);
}

void main() {
  testWidgets('lists the five tools with their state at 360 dp', (t) async {
    // tall enough that every card is built (the list is lazy)
    await pumpMarket(
      t,
      tools: allTools(installed: {'calendar': true, 'gmail': true}, reconnect: {'gmail': 'reconnect'}, account: 'sora@gmail.com'),
      size: const Size(360, 1600),
    );

    expect(find.widgetWithText(AppBar, 'Plugin'), findsOneWidget);
    for (final name in ['Google Calendar', 'Google Sheets', 'Google Docs', 'Google Drive', 'Gmail']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Terpasang'), findsNWidgets(2), reason: 'the Installed heading and the state of Calendar');
    expect(find.text('Perlu disambungkan ulang'), findsOneWidget);
    expect(find.text('Pasang'), findsNWidgets(3));
    expect(find.text('Sora bisa mengirim email atas namamu. Tidak bisa membaca emailmu.'), findsOneWidget);
    expect(find.text('Terhubung dengan sora@gmail.com'), findsNothing, reason: 'the account shows on the tool page');
    expect(t.takeException(), isNull, reason: 'no overflow at 360 dp');
  });

  testWidgets('the installed tools come first, then the recommended ones', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'calendar': true, 'gmail': true}), size: const Size(360, 1600));

    final connected = t.getTopLeft(find.text('Terpasang').first).dy;
    final available = t.getTopLeft(find.text('Rekomendasi')).dy;
    expect(t.getTopLeft(find.text('Google Calendar')).dy, inExclusiveRange(connected, available));
    expect(t.getTopLeft(find.text('Google Sheets')).dy, greaterThan(available));
  });

  testWidgets('with nothing installed there is no empty Installed section', (t) async {
    await pumpMarket(t, tools: allTools());
    expect(find.text('Terpasang'), findsNothing);
    expect(find.text('Rekomendasi'), findsOneWidget);
  });

  testWidgets('a tool needing reconnection gets a banner at the top that opens it', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'gmail': true}, reconnect: {'gmail': 'reconnect'}));
    const banner = 'Gmail perlu disambungkan ulang agar Sora bisa memakainya lagi.';
    expect(find.text(banner), findsOneWidget);
    await t.tap(find.text(banner));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Gmail'), findsOneWidget);
  });

  testWidgets('no banner while every installed tool works', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'gmail': true}));
    expect(find.textContaining('perlu disambungkan ulang agar'), findsNothing);
  });

  testWidgets('a wide window keeps the list readable and puts the tools in two columns', (t) async {
    await pumpMarket(t, tools: allTools(), size: const Size(1280, 800));
    final tiles = find.byType(ToolTile);
    expect(t.getSize(tiles.first).width, lessThanOrEqualTo(320), reason: 'half of the readable max width');
    expect(t.getTopLeft(tiles.at(0)).dy, t.getTopLeft(tiles.at(1)).dy, reason: 'side by side');
    expect(t.takeException(), isNull);
  });

  testWidgets('pulling down reloads the state', (t) async {
    final m = await pumpMarket(t, tools: allTools());
    m.server.tools['drive'] = {...m.server.tools['drive']!, 'installed': true};
    await t.fling(find.byType(ToolTile).first, const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.text('Terpasang'), findsNWidgets(2), reason: 'Drive is listed as installed now');
  });

  testWidgets('large text at 360 dp does not overflow', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'sheets': true}), scale: 1.6);
    expect(find.byType(ToolTile), findsWidgets);
    // the list, not the search field's own scrollable
    await t.scrollUntilVisible(
      find.text('Gmail'),
      200,
      scrollable: pluginsList,
    );
    expect(find.text('Gmail'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('tapping a tool opens its page', (t) async {
    await pumpMarket(t, tools: allTools());
    await t.tap(find.text('Google Sheets'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Google Sheets'), findsOneWidget);
    expect(find.text('Membuat spreadsheet, menambah baris dan membaca yang dibuat Sora.'), findsOneWidget);
  });

  testWidgets('when the server is unreachable the page says so and can try again', (t) async {
    await pumpMarket(t, tools: allTools(), fail: true);
    expect(find.text('Plugin-nya belum bisa dimuat.'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.byType(ToolTile), findsNothing);
  });
}
