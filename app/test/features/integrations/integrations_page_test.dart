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
  final api = ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(
        path: '/integrations',
        builder: (_, _) => IntegrationsPage(canInstall: canInstall),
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
    await pumpMarket(t, tools: allTools(installed: {'calendar': true, 'gmail': true}, reconnect: {'gmail': 'reconnect'}, account: 'sora@gmail.com'));

    expect(find.widgetWithText(AppBar, 'Integrasi'), findsOneWidget);
    for (final name in ['Google Calendar', 'Google Sheets', 'Google Docs', 'Google Drive', 'Gmail']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Terpasang'), findsOneWidget);
    expect(find.text('Perlu disambungkan ulang'), findsOneWidget);
    expect(find.text('Pasang'), findsNWidgets(3));
    expect(find.text('Sora bisa mengirim email atas namamu. Tidak bisa membaca emailmu.'), findsOneWidget);
    expect(find.text('Terhubung dengan sora@gmail.com'), findsNothing, reason: 'the account shows on the tool page');
    expect(t.takeException(), isNull, reason: 'no overflow at 360 dp');
  });

  testWidgets('a wide window keeps the list readable instead of stretching it', (t) async {
    await pumpMarket(t, tools: allTools(), size: const Size(1280, 800));
    final width = t.getSize(find.byType(ToolTile).first).width;
    expect(width, lessThanOrEqualTo(640), reason: 'the readable max width on a desktop window');
    expect(t.takeException(), isNull);
  });

  testWidgets('large text at 360 dp does not overflow', (t) async {
    await pumpMarket(t, tools: allTools(installed: {'sheets': true}), scale: 1.6);
    expect(find.byType(ToolTile), findsWidgets);
    await t.scrollUntilVisible(find.text('Gmail'), 200);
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
    expect(find.text('Integrasinya belum bisa dimuat.'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.byType(ToolTile), findsNothing);
  });
}
