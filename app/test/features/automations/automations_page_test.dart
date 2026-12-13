import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/automations/data/automations_repository.dart';
import 'package:sora/features/automations/view/automations_page.dart';

import '../../support/fake_server.dart';

/// The server's /automations routes over a mutable list.
class FakeAutomations implements HttpClientAdapter {
  FakeAutomations(this.items);

  final List<Map<String, Object?>> items;
  final calls = <String>[];
  int _next = 1;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    final raw = body == null ? '' : await utf8.decodeStream(body);
    final sent = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw) as Map<String, Object?>;
    if (o.path == '/automations' && o.method == 'GET') return _json(200, {'automations': items});
    if (o.path == '/automations' && o.method == 'POST') {
      final created = {...sent, 'id': 'a-${_next++}', 'next_run': 1796256000, 'last_run': null, 'last_status': null, 'last_summary': null};
      items.add(created);
      return _json(200, created);
    }
    final id = RegExp(r'^/automations/([\w-]+)').firstMatch(o.path)?.group(1);
    if (id != null && o.method == 'PUT') {
      final i = items.indexWhere((a) => a['id'] == id);
      items[i] = {...items[i], ...sent};
      return _json(200, items[i]);
    }
    if (id != null && o.method == 'DELETE') {
      items.removeWhere((a) => a['id'] == id);
      return ResponseBody.fromString('', 204);
    }
    if (id != null && o.path.endsWith('/run') && o.method == 'POST') return _json(202, {'queued': true});
    return _json(404, {'error': 'not found'});
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> automation({
  String id = 'a-1',
  String name = 'Ringkasan pagi',
  bool enabled = true,
  String? lastStatus = 'ok',
  String? lastSummary = 'Hari ini ada 2 acara dan 3 to-do.',
}) => {
  'id': id,
  'name': name,
  'prompt': 'tiap jam 7 pagi ringkas agenda dan to-do hari ini',
  'kind': 'daily',
  'minute': 420,
  'days': const <int>[],
  'tz_offset': 25200,
  'enabled': enabled,
  'next_run': 1796256000,
  'last_run': 1796250000,
  'last_status': lastStatus,
  'last_summary': lastSummary,
};

Future<FakeAutomations> pumpAutomations(WidgetTester t, {List<Map<String, Object?>>? items, Size size = const Size(360, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
  final server = FakeAutomations(items ?? [automation()]);
  // signed in: the client sends nothing without a session
  final api = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: server);
  final repo = AutomationsRepository(api);
  // the prefetch the app does at sign-in: the page must open from it, no spinner. Real async work: the widget
  // test's fake clock would never finish it
  await t.runAsync(repo.prefetch);
  await t.pumpWidget(
    RepositoryProvider.value(
      value: repo,
      child: MaterialApp(
        home: const AutomationsPage(),
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
      ),
    ),
  );
  await t.pumpAndSettle();
  return server;
}

void main() {
  testWidgets('lists the automations from the prefetch, with no loading', (t) async {
    await pumpAutomations(t, items: [automation(), automation(id: 'a-2', name: 'Rekap Jumat', enabled: false)]);

    expect(find.widgetWithText(AppBar, 'Otomasi'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the first frame already has the rows');
    expect(find.text('Ringkasan pagi'), findsOneWidget);
    expect(find.text('Rekap Jumat'), findsOneWidget);
    expect(find.text('Setiap hari pukul 07.00'), findsNWidgets(2));
    // the off one: its switch is off (the row is dimmed, no next-run line in the list design)
    expect(t.widgetList<Switch>(find.byType(Switch)).map((w) => w.value), [true, false]);
    expect(find.text('Selesai: Hari ini ada 2 acara dan 3 to-do.'), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('the switch turns one off on the server', (t) async {
    final server = await pumpAutomations(t);

    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();

    expect(server.calls, contains('PUT /automations/a-1'));
    expect(server.items.single['enabled'], false);
  });

  testWidgets('deleting asks first, then removes it', (t) async {
    final server = await pumpAutomations(t);

    await t.longPress(find.text('Ringkasan pagi')); // the row's actions sheet
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect(server.calls.where((c) => c.startsWith('DELETE')), isEmpty, reason: 'nothing deleted before confirming');

    final dialog = find.byType(AlertDialog);
    await t.tap(find.descendant(of: dialog, matching: find.widgetWithText(FilledButton, 'Hapus')));
    await t.pumpAndSettle();

    expect(server.calls, contains('DELETE /automations/a-1'));
    expect(find.text('Ringkasan pagi'), findsNothing);
    expect(find.text('Belum ada otomasi'), findsOneWidget);
  });

  testWidgets('run now tells the server and says it is running', (t) async {
    final server = await pumpAutomations(t);

    await t.longPress(find.text('Ringkasan pagi')); // the row's actions sheet
    await t.pumpAndSettle();
    await t.tap(find.text('Jalankan sekarang'));
    await t.pumpAndSettle();

    expect(server.calls, contains('POST /automations/a-1/run'));
    expect(find.text('Sora sedang menjalankannya. Muat ulang sebentar lagi untuk hasilnya.'), findsOneWidget);
  });

  testWidgets('the sheet saves a new automation', (t) async {
    final server = await pumpAutomations(t);

    await t.tap(find.text('Otomasi baru'));
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Rekap pengeluaran');
    await t.enterText(fields.at(1), 'tiap Jumat jam 17 rekap pengeluaran minggu ini');
    await t.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await t.pumpAndSettle();

    expect(server.calls, contains('POST /automations'));
    final sent = server.items.last;
    expect(sent['name'], 'Rekap pengeluaran');
    expect(sent['kind'], 'daily');
    expect(sent['enabled'], true);
    expect(find.text('Rekap pengeluaran'), findsOneWidget);
  });
}
