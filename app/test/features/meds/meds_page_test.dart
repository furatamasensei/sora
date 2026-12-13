import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/week_start_cubit.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/agenda/view/widgets/calendar_grid.dart';
import 'package:sora/features/meds/data/meds_repository.dart';
import 'package:sora/features/meds/view/meds_page.dart';

class _MemSessions implements SessionStore {
  @override
  Future<String?> read() async => 'tok';
  @override
  Future<String?> account() async => null;
  @override
  Future<int?> expiresAt() async => null;
  @override
  Future<void> write(String t, {String? account, int? expiresAt}) async {}
  @override
  Future<void> clear() async {}
}

class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.meds);

  final Map<String, Object?> meds;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    final raw = body == null ? '' : await utf8.decodeStream(body);
    if (o.path == '/meds') {
      if (o.method == 'PUT' && raw.isNotEmpty) {
        final changes = jsonDecode(raw) as Map;
        for (final e in changes.entries) {
          if (e.value == null) {
            meds.remove('${e.key}');
          } else {
            meds['${e.key}'] = e.value;
          }
        }
      }
      return ResponseBody.fromString(
        jsonEncode(meds),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'error': 'not found'}),
      404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<_FakeServer> _pumpMeds(
  WidgetTester t, {
  Map<String, Object?>? meds,
  Size size = const Size(800, 600),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = _FakeServer(meds ?? {});
  final api = ApiClient(sessions: _MemSessions(), cacheStore: MemCacheStore(), adapter: server);
  final repo = MedsRepository(api);

  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        BlocProvider<WeekStartCubit>.value(value: WeekStartCubit(read: () => null, write: (_) {})),
        RepositoryProvider<MedsRepository>.value(value: repo),
      ],
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: MedsPage(clock: () => DateTime(2026, 12, 1, 8, 0)),
        builder: (c, child) => withFlutterMaterial(c, child!),
      ),
    ),
  );
  await t.pumpAndSettle();
  return server;
}

/// Whether the strip draws a red mark: the ring around a past day's number.
bool _hasRedMark(WidgetTester t) => t
    .widgetList<Container>(find.descendant(of: find.byType(CalendarGrid), matching: find.byType(Container)))
    .any((c) {
      final d = c.decoration;
      return d is BoxDecoration && d.border != null;
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets("the day lists its doses, the strip marks a taken day and a missed one", (t) async {
    final server = await _pumpMeds(
      t,
      meds: {
        'med1': {
          'name': 'Amoxicillin',
          'amount': 1,
          'unit': 'tablet',
          'slots': [
            {'part': 'pagi', 'time': '07:00'},
          ],
          'start': '2026-11-30',
          'end': '2026-12-03',
        },
      },
    );

    expect(find.widgetWithText(AppBar, 'Obat'), findsOneWidget);
    expect(find.text('Amoxicillin'), findsOneWidget);
    expect(find.text('1 tablet'), findsOneWidget);
    expect(find.text('07:00'), findsOneWidget);
    // 30 Nov is past with its dose untaken: a red mark
    expect(_hasRedMark(t), isTrue);

    // the only dose of the day, marked taken at the current time
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();

    final saved = server.meds['med1'] as Map;
    expect(saved['taken'], {'2026-12-01/pagi': '08:00'});
    expect(_hasRedMark(t), isTrue, reason: '30 Nov is still open');
    // today is complete: its number gives way to a green check
    expect(find.text('1'), findsNothing);
  });

  testWidgets('a day with no medicine due keeps its number', (t) async {
    await _pumpMeds(t);

    expect(find.text('Belum ada obat hari ini'), findsOneWidget);
    expect(_hasRedMark(t), isFalse);
    expect(find.text('1'), findsWidgets, reason: 'today keeps its number');
  });

  testWidgets('the settings sheet turns the reminders and Google Calendar on and off', (t) async {
    final server = await _pumpMeds(
      t,
      meds: {
        'med1': {
          'name': 'Amoxicillin',
          'amount': 1,
          'unit': 'tablet',
          'slots': [
            {'part': 'pagi', 'time': '07:00'},
          ],
          'start': '2026-12-01',
        },
      },
    );

    await t.tap(find.byIcon(TablerIcons.settings));
    await t.pumpAndSettle();

    expect(find.text('Pengingat obat'), findsWidgets);
    final gcal = find.text('Kirim ke Google Calendar');
    expect(gcal, findsOneWidget);
    await t.tap(gcal);
    await t.pumpAndSettle();

    expect(server.meds['_prefs'], {'remind': true, 'gcal': true});
  });
}
