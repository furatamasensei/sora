import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/widgets/labeled_field.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/agenda/view/agenda_page.dart';
import 'package:sora/features/agenda/view/widgets/calendar_grid.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/ui/voice/voice_ring.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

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

class _FakeGoogleAuth implements GoogleAuth {
  _FakeGoogleAuth(this.code);
  final String? code;
  int serverAuthCodeCalls = 0;

  @override
  Future<String?> serverAuthCode(List<String> scopes) async {
    serverAuthCodeCalls++;
    return code;
  }

  @override
  bool get cancellable => false;

  @override
  void cancel() {}

  @override
  Future<Profile?> quietProfile() async => null;

  @override
  Future<GoogleIdentity?> quietSignIn() async => null;

  @override
  Future<GoogleIdentity> signIn() => throw UnimplementedError();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> prepareSignIn() async {}

  @override
  Stream<GoogleIdentity>? get signInEvents => null;
}

class _FakeServer implements HttpClientAdapter {
  _FakeServer({
    Map<String, Object?>? agenda,
    Map<String, Object?>? notes,
    this.connected = false,
  }) : agenda = agenda ?? {},
       notes = notes ?? {};

  final Map<String, Object?> agenda;
  final Map<String, Object?> notes;
  bool connected;
  final List<String> calls = [];
  Map<String, Object?>? syncPulledEvents;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    final rawBody = body == null ? '' : await utf8.decodeStream(body);
    final decoded = rawBody.isEmpty ? null : jsonDecode(rawBody);

    if (o.path == '/calendar/status') {
      return _json(200, {'connected': connected});
    }
    if (o.path == '/integrations/calendar/install') {
      connected = true;
      return _json(200, {'connected': true});
    }
    if (o.path == '/agenda/sync') {
      if (!connected) return _json(409, {'error': 'calendar not connected'});
      if (syncPulledEvents != null) {
        agenda.addAll(syncPulledEvents!);
      }
      return _json(200, {'events': agenda, 'notes_updated': false, 'synced_at': 1764633600});
    }
    if (o.path == '/agenda') {
      if (o.method == 'PUT' && decoded is Map) {
        for (final e in decoded.entries) {
          if (e.value == null) {
            agenda.remove('${e.key}');
          } else {
            agenda['${e.key}'] = e.value;
          }
        }
      }
      return _json(200, agenda);
    }
    if (o.path == '/notes') {
      if (o.method == 'PUT' && decoded is Map) {
        for (final e in decoded.entries) {
          if (e.value == null) {
            notes.remove('${e.key}');
          } else {
            notes['${e.key}'] = e.value;
          }
        }
      }
      return _json(200, notes);
    }
    if (o.path == '/settings') {
      return _json(200, <String, Object?>{});
    }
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

class _SpyTodoRepository extends TodoRepository {
  _SpyTodoRepository(super.api);

  int updateCalls = 0;

  @override
  Future<List<TodoItem>?> update(String name, List<TodoItem> Function(List<TodoItem>) change) {
    updateCalls++;
    return super.update(name, change);
  }
}

Future<({
  _FakeServer server,
  _SpyTodoRepository todoRepo,
  _FakeGoogleAuth google,
})> _pumpAgenda(
  WidgetTester t, {
  Map<String, Object?>? agenda,
  Map<String, Object?>? notes,
  bool connected = false,
  DateTime? now,
  Size size = const Size(800, 600),
  double textScale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = _FakeServer(agenda: agenda, notes: notes, connected: connected);
  final api = ApiClient(sessions: _MemSessions(), cacheStore: MemCacheStore(), adapter: server);
  final google = _FakeGoogleAuth('server-auth-code');
  final agendaRepo = AgendaRepository(api);
  final todoRepo = _SpyTodoRepository(api);
  final calendarRepo = CalendarRepository(api: api, google: google);

  DateTime clock() => now ?? DateTime(2026, 12, 1, 8, 0);
  // the agenda's quiet link goes to the Integrasi page
  final router = GoRouter(
    initialLocation: '/agenda',
    routes: [
      GoRoute(path: '/agenda', builder: (_, _) => AgendaPage(clock: clock)),
      GoRoute(path: '/integrations', builder: (_, _) => const Scaffold(body: Center(child: Text('Halaman Integrasi')))),
    ],
  );

  // an event with a reminder asks for notifications through the engine: granted here
  final engine = _MockEngine();
  when(() => engine.ensure(any())).thenAnswer((_) async => true);
  when(() => engine.ringState).thenReturn(VoiceRingState.idle);
  when(() => engine.devices).thenReturn(const []);
  when(() => engine.capabilities).thenReturn(const []);
  when(() => engine.blocked).thenReturn('');
  when(() => engine.showHeard).thenReturn(false);
  when(() => engine.speaking).thenReturn(false);
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        BlocProvider<EngineCubit>.value(value: EngineCubit(engine)),
        RepositoryProvider<AgendaRepository>.value(value: agendaRepo),
        RepositoryProvider<TodoRepository>.value(value: todoRepo),
        RepositoryProvider<CalendarRepository>.value(value: calendarRepo),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
          child: withFlutterMaterial(c, child!),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();

  return (server: server, todoRepo: todoRepo, google: google);
}

class _MockEngine extends Mock implements Engine {}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('renders monthly grid, toggles to weekly view, and shows events + dated to-dos for selected date', (t) async {
    await _pumpAgenda(
      t,
      agenda: {
        'ev1': {
          'title': 'Meeting tim',
          'start': '2026-12-02T09:00',
          'end': '2026-12-02T10:00',
          'location': 'Kantor',
          'gcal_id': 'g1',
        },
      },
      notes: {
        '_inbox': [
          {'text': 'Bayar listrik', 'due': '2026-12-02T14:00', 'done': false},
        ],
      },
    );

    expect(find.widgetWithText(AppBar, 'Agenda'), findsOneWidget);
    expect(find.text('Desember 2026'), findsOneWidget);
    // Indonesian puts Sunday first in the CLDR data Material follows
    for (final wd in ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab']) {
      expect(find.text(wd), findsOneWidget);
    }
    // Monthly grid shows day 25 of December, weekly view starting Dec 1 will hide it.
    expect(find.text('25'), findsOneWidget);
    expect(find.text('Belum ada agenda di hari ini'), findsOneWidget);

    // Select Dec 2, 2026.
    await t.tap(find.text('2').first);
    await t.pumpAndSettle();

    expect(find.text('Rabu, 2 Des 2026'), findsOneWidget);
    expect(find.text('2 agenda'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
    expect(find.text('Meeting tim'), findsOneWidget);
    expect(find.text('09:00 - 10:00 · Kantor'), findsOneWidget);
    expect(find.text('Bayar listrik'), findsOneWidget);
    expect(find.text('To-do utama'), findsOneWidget);

    // Toggle to weekly view: day 25 is no longer in the 1-week strip.
    await t.tap(find.byTooltip('Tampilan minggu'));
    await t.pumpAndSettle();
    expect(find.text('25'), findsNothing);
    expect(find.text('Meeting tim'), findsOneWidget);
    expect(find.byTooltip('Tampilan bulan'), findsOneWidget);
  });

  testWidgets('toggling a dated to-do checkbox calls TodoRepository.update and updates UI state', (t) async {
    final env = await _pumpAgenda(
      t,
      notes: {
        'tagihan': [
          {'text': 'Bayar air', 'due': '2026-12-01', 'done': false},
        ],
      },
    );

    expect(find.text('Bayar air'), findsOneWidget);
    expect(find.text('Sepanjang hari'), findsOneWidget);
    expect(find.text('tagihan'), findsOneWidget);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();

    expect(env.todoRepo.updateCalls, 1);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    final savedTitle = t.widget<Text>(find.text('Bayar air'));
    expect(savedTitle.style?.decoration, TextDecoration.lineThrough);
    expect((env.server.notes['tagihan'] as List).first['done'], isTrue);
  });

  testWidgets('adds, edits, and deletes an Agenda event through EventSheet', (t) async {
    final env = await _pumpAgenda(t);

    // Add flow
    await t.tap(find.byTooltip('Tambah agenda'));
    await t.pumpAndSettle();
    expect(find.text('Tambah Agenda'), findsOneWidget);

    // Empty title validation
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Judul wajib diisi'), findsOneWidget);

    Finder field(String label) =>
        find.descendant(of: find.widgetWithText(LabeledField, label), matching: find.byType(TextField));
    await t.enterText(field('Judul agenda'), 'Rapat proyek');
    await t.enterText(field('Lokasi (opsional)'), 'Ruang A');
    // the pinned action row covers the sheet's bottom: scroll the reminder field into view first
    await t.ensureVisible(find.text('Tidak ada'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tidak ada'));
    await t.pumpAndSettle();
    await t.tap(find.text('15 menit sebelum').last);
    await t.pumpAndSettle();

    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();

    expect(find.text('Rapat proyek'), findsOneWidget);
    expect(find.text('09:00 - 10:00 · Ruang A'), findsOneWidget);
    expect(env.server.agenda.values.whereType<Map>().any((e) => e['title'] == 'Rapat proyek'), isTrue);

    // Edit flow
    await t.tap(find.text('Rapat proyek'));
    await t.pumpAndSettle();
    expect(find.text('Edit Agenda'), findsOneWidget);

    await t.enterText(field('Judul agenda'), 'Rapat proyek final');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();

    expect(find.text('Rapat proyek final'), findsOneWidget);
    expect(env.server.agenda.values.whereType<Map>().any((e) => e['title'] == 'Rapat proyek final'), isTrue);

    // Delete flow with confirmation dialog
    await t.tap(find.text('Rapat proyek final'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect(find.text('Hapus agenda?'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Hapus'));
    await t.pumpAndSettle();

    expect(find.text('Rapat proyek final'), findsNothing);
    expect(find.text('Belum ada agenda di hari ini'), findsOneWidget);
    expect(env.server.agenda, isEmpty);
  });

  testWidgets('no connect banner: a quiet Integrasi link, and no sync button while Calendar is not installed', (t) async {
    final env = await _pumpAgenda(t, connected: false);

    expect(find.text('Hubungkan'), findsNothing);
    expect(find.text('Hubungkan Google Calendar untuk sinkronisasi otomatis'), findsNothing);
    expect(find.byTooltip('Sinkronkan Google Calendar'), findsNothing);
    expect(env.google.serverAuthCodeCalls, 0);

    await t.tap(find.text('Integrasi'));
    await t.pumpAndSettle();
    expect(find.text('Halaman Integrasi'), findsOneWidget, reason: 'the link opens the Integrasi page');
    expect(env.server.calls, isNot(contains('POST /integrations/calendar/install')));
  });

  testWidgets('with Calendar installed the sync button pulls Google events', (t) async {
    final env = await _pumpAgenda(t, connected: true);

    expect(find.byTooltip('Sinkronkan Google Calendar'), findsOneWidget);
    expect(find.text('Integrasi'), findsNothing, reason: 'nothing to install when Calendar is working');

    env.server.syncPulledEvents = {
      'gcal_ev': {
        'title': 'Dari Google',
        'start': '2026-12-01T11:00',
        'end': '2026-12-01T12:00',
        'gcal_id': 'gcal_ev',
      },
    };

    await t.tap(find.byTooltip('Sinkronkan Google Calendar'));
    await t.pumpAndSettle();

    expect(env.server.calls, contains('POST /agenda/sync'));
    expect(find.text('Dari Google'), findsOneWidget);
    expect(find.text('Tersinkron ke Google Calendar'), findsOneWidget);
  });

  testWidgets('the month swipes to the next with a slide, and its title picks any month and year', (t) async {
    await _pumpAgenda(t, size: const Size(360, 740));
    expect(find.text('Desember 2026'), findsOneWidget);

    // a swipe slides the next month in: halfway, both months are on screen
    final g = await t.startGesture(t.getCenter(find.text('15')));
    await g.moveBy(const Offset(-20, 0)); // past the drag slop
    await t.pump();
    await g.moveBy(const Offset(-130, 0));
    await t.pump();
    expect(find.text('31'), findsWidgets, reason: 'December still showing');
    expect(find.text('Januari 2027'), findsNothing, reason: 'the title turns once the page settles');
    expect(find.text('28'), findsAtLeastNWidgets(2), reason: 'January sliding in beside it');
    await g.moveBy(const Offset(-60, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Januari 2027'), findsOneWidget);

    await t.tap(find.byTooltip('Bulan sebelumnya'));
    await t.pumpAndSettle();
    expect(find.text('Desember 2026'), findsOneWidget);

    await t.tap(find.text('Desember 2026'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('2027'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mar'));
    await t.pumpAndSettle();
    expect(find.text('Maret 2027'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('after a swipe, switching between month and week keeps the date (never the year 2466)', (t) async {
    await _pumpAgenda(t, size: const Size(360, 740));
    await t.fling(find.text('15'), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.text('Januari 2027'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byTooltip('Tampilan minggu'));
      await t.pumpAndSettle();
      expect(find.textContaining('2466'), findsNothing);
      expect(find.textContaining('2027'), findsWidgets);
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Tampilan bulan'));
      await t.pumpAndSettle();
      expect(find.textContaining('2027'), findsWidgets, reason: 'back in months, still 2027');
    }
  });

  testWidgets('a computer window puts the month beside the day, with no overflow', (t) async {
    await _pumpAgenda(t, size: const Size(1280, 800));

    final grid = t.getRect(find.byType(CalendarGrid));
    final day = t.getRect(find.text('Selasa, 1 Des 2026'));
    expect(day.left, greaterThan(grid.right), reason: 'side by side on a wide window');
    expect(t.takeException(), isNull);
  });

  testWidgets('a phone stacks the month above the day, with no overflow', (t) async {
    await _pumpAgenda(t, size: const Size(360, 740));

    final grid = t.getRect(find.byType(CalendarGrid));
    final day = t.getRect(find.text('Selasa, 1 Des 2026'));
    expect(day.top, greaterThan(grid.bottom));
    expect(t.takeException(), isNull);
  });

  testWidgets('large text on a phone still fits', (t) async {
    await _pumpAgenda(t, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });
}
