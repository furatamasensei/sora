import 'dart:async';
import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/core/load_status.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/agenda/bloc/agenda_cubit.dart';
import 'package:sora/features/agenda/data/agenda_event.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/auth/data/google_auth.dart';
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

class _FakeGoogleAuth extends Mock implements GoogleAuth {
  _FakeGoogleAuth(this.code);
  final String? code;
  @override
  Future<String?> serverAuthCode(List<String> scopes) async => code;
}

class _FakeAgendaAdapter implements HttpClientAdapter {
  Map<String, Object?> agenda = {};
  bool failSync = false;
  int syncStatus = 200;
  Duration? syncTimeout;
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    if (o.path == '/integrations/calendar/install') {
      return _json(200, {'connected': true});
    }
    if (o.path == '/agenda/sync') {
      syncTimeout = o.receiveTimeout;
      if (failSync) return _json(502, {'error': 'google: down'});
      if (syncStatus != 200) return _json(syncStatus, {'error': 'calendar not connected'});
      return _json(200, {'events': agenda, 'notes_updated': false, 'synced_at': 1764547300});
    }
    if (o.path == '/agenda') {
      if (o.method == 'PUT') {
        final patch = (jsonDecode(await utf8.decodeStream(body!)) as Map).cast<String, Object?>();
        patch.forEach((k, v) => v == null ? agenda.remove(k) : agenda[k] = v);
      }
      return _json(200, agenda);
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

class MockAgendaRepo extends Mock implements AgendaRepository {}

class MockTodoRepo extends Mock implements TodoRepository {}

class MockCalendarRepo extends Mock implements CalendarRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      AgendaEvent(
        id: 'ag0',
        title: 'fallback',
        start: DateTime(2026, 12, 1, 9),
        end: DateTime(2026, 12, 1, 10),
      ),
    );
    registerFallbackValue((List<TodoItem> l) => l);
  });

  group('AgendaEvent & AgendaDisplayItem', () {
    test('JSON round-trip preserves fields and omits empty/null optionals', () {
      final json = {
        'title': 'Meeting tim',
        'start': '2026-12-02T05:00',
        'end': '2026-12-02T06:00',
        'location': 'Kantor',
        'desc': 'Bahas rilis 007',
        'notify_minutes_before': 15,
        'gcal_id': 'e9a8b7c6',
        'gcal_hash': 'a1b2c3d4e5f60718',
        'recurrence': ['RRULE:FREQ=WEEKLY;COUNT=4'],
        'updated': 1764547200,
      };
      final ev = AgendaEvent.fromJson('ag1', json);
      expect(ev.allDay, isFalse);
      expect(ev.start, DateTime(2026, 12, 2, 5, 0));
      expect(ev.end, DateTime(2026, 12, 2, 6, 0));
      expect(ev.toJson(), json);

      final allDay = AgendaEvent.fromJson('ag2', {
        'title': 'Libur',
        'start': '2026-12-25',
        'end': '2026-12-26',
      });
      expect(allDay.allDay, isTrue);
      expect(allDay.toJson(), {
        'title': 'Libur',
        'start': '2026-12-25',
        'end': '2026-12-26',
        'all_day': true,
      });
    });

    test('occursOn handles single-day, all-day exclusive end, and multi-day spans', () {
      final allDayOne = AgendaEvent(
        id: 'a1',
        title: 'Cuti',
        start: DateTime(2026, 12, 2),
        end: DateTime(2026, 12, 3),
        allDay: true,
      );
      expect(allDayOne.occursOn(DateTime(2026, 12, 1)), isFalse);
      expect(allDayOne.occursOn(DateTime(2026, 12, 2)), isTrue);
      expect(allDayOne.occursOn(DateTime(2026, 12, 3)), isFalse, reason: 'all-day end is exclusive');

      final multiAllDay = AgendaEvent(
        id: 'a2',
        title: 'Konferensi',
        start: DateTime(2026, 12, 10),
        end: DateTime(2026, 12, 13),
        allDay: true,
      );
      expect(multiAllDay.occursOn(DateTime(2026, 12, 10)), isTrue);
      expect(multiAllDay.occursOn(DateTime(2026, 12, 11)), isTrue);
      expect(multiAllDay.occursOn(DateTime(2026, 12, 12)), isTrue);
      expect(multiAllDay.occursOn(DateTime(2026, 12, 13)), isFalse);

      final overnight = AgendaEvent(
        id: 'a3',
        title: 'Deploy malam',
        start: DateTime(2026, 12, 4, 22, 0),
        end: DateTime(2026, 12, 5, 2, 0),
      );
      expect(overnight.occursOn(DateTime(2026, 12, 4)), isTrue);
      expect(overnight.occursOn(DateTime(2026, 12, 5)), isTrue);
      expect(overnight.occursOn(DateTime(2026, 12, 6)), isFalse);
    });

    test('occursOn handles DAILY, WEEKLY, MONTHLY, YEARLY RRULEs with INTERVAL, COUNT, UNTIL, BYDAY', () {
      final daily = AgendaEvent(
        id: 'r1',
        title: 'Olahraga',
        start: DateTime(2026, 12, 1, 6, 0),
        end: DateTime(2026, 12, 1, 7, 0),
        recurrence: const ['RRULE:FREQ=DAILY;INTERVAL=2;COUNT=3'],
      );
      expect(daily.occursOn(DateTime(2026, 12, 1)), isTrue);
      expect(daily.occursOn(DateTime(2026, 12, 2)), isFalse);
      expect(daily.occursOn(DateTime(2026, 12, 3)), isTrue);
      expect(daily.occursOn(DateTime(2026, 12, 5)), isTrue);
      expect(daily.occursOn(DateTime(2026, 12, 7)), isFalse, reason: 'stopped after COUNT=3');

      // 2026-12-01 is Tuesday (TU)
      final weekly = AgendaEvent(
        id: 'r2',
        title: 'Standup',
        start: DateTime(2026, 12, 1, 9, 0),
        end: DateTime(2026, 12, 1, 9, 30),
        recurrence: const ['RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=TU,TH;UNTIL=20261210'],
      );
      expect(weekly.occursOn(DateTime(2026, 12, 1)), isTrue); // Tue
      expect(weekly.occursOn(DateTime(2026, 12, 2)), isFalse); // Wed
      expect(weekly.occursOn(DateTime(2026, 12, 3)), isTrue); // Thu
      expect(weekly.occursOn(DateTime(2026, 12, 8)), isTrue); // Tue
      expect(weekly.occursOn(DateTime(2026, 12, 10)), isTrue); // Thu == UNTIL
      expect(weekly.occursOn(DateTime(2026, 12, 15)), isFalse); // past UNTIL

      final monthly = AgendaEvent(
        id: 'r3',
        title: 'Gajian',
        start: DateTime(2026, 1, 25, 8, 0),
        end: DateTime(2026, 1, 25, 9, 0),
        recurrence: const ['RRULE:FREQ=MONTHLY;INTERVAL=2;COUNT=3'],
      );
      expect(monthly.occursOn(DateTime(2026, 1, 25)), isTrue);
      expect(monthly.occursOn(DateTime(2026, 2, 25)), isFalse);
      expect(monthly.occursOn(DateTime(2026, 3, 25)), isTrue);
      expect(monthly.occursOn(DateTime(2026, 5, 25)), isTrue);
      expect(monthly.occursOn(DateTime(2026, 7, 25)), isFalse);

      final yearly = AgendaEvent(
        id: 'r4',
        title: 'Ulang tahun',
        start: DateTime(2024, 2, 29),
        end: DateTime(2024, 3, 1),
        allDay: true,
        recurrence: const ['RRULE:FREQ=YEARLY;INTERVAL=1'],
      );
      expect(yearly.occursOn(DateTime(2024, 2, 29)), isTrue);
      expect(yearly.occursOn(DateTime(2025, 2, 28)), isFalse);
      expect(yearly.occursOn(DateTime(2028, 2, 29)), isTrue);
    });

    test('AgendaDisplayItem exposes unified getters for events and todos', () {
      final evItem = AgendaDisplayItem.event(
        AgendaEvent(
          id: 'e1',
          title: 'Dokter',
          start: DateTime(2026, 12, 2, 14, 0),
          end: DateTime(2026, 12, 2, 15, 0),
          gcalId: 'gc1',
        ),
      );
      expect(evItem.isTodo, isFalse);
      expect(evItem.isDone, isFalse);
      expect(evItem.allDay, isFalse);
      expect(evItem.timeLabel, '14:00 - 15:00');
      expect(evItem.isSyncedToGoogle, isTrue);

      final todoItem = AgendaDisplayItem.todo(
        listName: 'rumah',
        path: const ['Bayar air'],
        item: TodoItem('Bayar air', done: true, due: DateTime(2026, 12, 2), dueHasTime: false),
      );
      expect(todoItem.isTodo, isTrue);
      expect(todoItem.isDone, isTrue);
      expect(todoItem.allDay, isTrue);
      expect(todoItem.timeLabel, 'Seharian');
      expect(todoItem.isSyncedToGoogle, isFalse);
    });
  });

  group('AgendaRepository & CalendarRepository', () {
    test('followSora refreshes on tool_call/tool_result involving kalender or daftar', () async {
      final server = _FakeAgendaAdapter()
        ..agenda = {
          'ag1': {'title': 'Dari Sora', 'start': '2026-12-02T05:00', 'end': '2026-12-02T06:00'},
        };
      final api = ApiClient(sessions: _MemSessions(), cacheStore: MemCacheStore(), adapter: server);
      final repo = AgendaRepository(api);
      final ctrl = StreamController<({String kind, String text})>.broadcast();
      var notifications = 0;
      final changeSub = repo.changes.listen((_) => notifications++);
      final soraSub = repo.followSora(ctrl.stream);

      ctrl.add((kind: 'tool_call', text: 'cari_web'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(repo.snapshot, isNull);
      expect(notifications, 0);

      final firstRefresh = repo.changes.first;
      ctrl.add((kind: 'tool_result', text: 'kalender: berhasil ditambah'));
      await firstRefresh;
      expect(repo.snapshot?['ag1']?.title, 'Dari Sora');
      expect(notifications, 1);

      final secondRefresh = repo.changes.first;
      ctrl.add((kind: 'tool_call', text: 'daftar'));
      await secondRefresh;
      expect(notifications, 2);

      await soraSub.cancel();
      await changeSub.cancel();
      await ctrl.close();
    });

    test('a Google sync waits 2 minutes (its own route), not the 30 s default', () async {
      final server = _FakeAgendaAdapter();
      final repo = AgendaRepository(ApiClient(sessions: _MemSessions(), cacheStore: MemCacheStore(), adapter: server));
      await repo.syncGoogle();
      expect(server.syncTimeout, const Duration(minutes: 2));
    });

    test('CalendarRepository.connect triggers best-effort POST /agenda/sync and ignores sync errors', () async {
      final server = _FakeAgendaAdapter()..failSync = true;
      final api = ApiClient(sessions: _MemSessions(), cacheStore: MemCacheStore(), adapter: server);
      final cal = CalendarRepository(api: api, google: _FakeGoogleAuth('auth-code'));

      expect(await cal.connect(), isTrue);
      expect(server.calls, ['POST /integrations/calendar/install', 'POST /agenda/sync']);
    });
  });

  group('AgendaCubit', () {
    late MockAgendaRepo agendaRepo;
    late MockTodoRepo todoRepo;
    late MockCalendarRepo calendarRepo;
    late StreamController<void> changesCtrl;

    final today = DateTime(2026, 12, 2);
    final evMorning = AgendaEvent(
      id: 'ag1',
      title: 'Meeting pagi',
      start: DateTime(2026, 12, 2, 5, 0),
      end: DateTime(2026, 12, 2, 6, 0),
      gcalId: 'g1',
    );
    final evAllDay = AgendaEvent(
      id: 'ag2',
      title: 'Acara seharian',
      start: DateTime(2026, 12, 2),
      end: DateTime(2026, 12, 3),
      allDay: true,
    );
    final todoTimed = TodoItem('Bayar listrik', due: DateTime(2026, 12, 2, 9, 0));
    final subAllDay = TodoItem('Beli materai', due: DateTime(2026, 12, 2), dueHasTime: false);
    final parentWithSub = TodoItem('Urus dokumen', children: [subAllDay]);

    setUp(() {
      agendaRepo = MockAgendaRepo();
      todoRepo = MockTodoRepo();
      calendarRepo = MockCalendarRepo();
      changesCtrl = StreamController<void>.broadcast();

      when(() => agendaRepo.snapshot).thenReturn(null);
      when(() => agendaRepo.lastSync).thenReturn(null);
      when(() => agendaRepo.changes).thenAnswer((_) => changesCtrl.stream);
      when(() => agendaRepo.cached()).thenAnswer((_) async => null);
      when(() => agendaRepo.fetch()).thenAnswer((_) async => (events: {'ag1': evMorning, 'ag2': evAllDay}, stale: false));

      when(() => todoRepo.snapshot).thenReturn(null);
      when(() => todoRepo.cached()).thenAnswer((_) async => null);
      when(() => todoRepo.fetch()).thenAnswer(
        (_) async => (
          lists: {
            '_inbox': [todoTimed],
            'kerja': [parentWithSub],
          },
          stale: false,
        ),
      );

      when(() => calendarRepo.connected()).thenAnswer((_) async => true);
    });

    tearDown(() async {
      await changesCtrl.close();
    });

    AgendaCubit buildCubit() => AgendaCubit(
      agenda: agendaRepo,
      todo: todoRepo,
      calendar: calendarRepo,
      clock: () => DateTime(2026, 12, 2, 8, 30),
    );

    test('a calendar known to be connected shows its sync button from the first frame', () {
      when(() => calendarRepo.known).thenReturn(true);
      final c = buildCubit();
      expect(c.state.connected, isTrue);
      c.close();
    });

    blocTest<AgendaCubit, AgendaState>(
      'load shows cached data immediately, then fresh server data and connection status',
      setUp: () {
        when(() => agendaRepo.cached()).thenAnswer((_) async => {'ag1': evMorning});
        when(() => todoRepo.cached()).thenAnswer((_) async => {'_inbox': [todoTimed]});
      },
      build: buildCubit,
      act: (c) => c.load(),
      expect: () => [
        AgendaState(
          status: LoadStatus.ready,
          events: {'ag1': evMorning},
          todos: {'_inbox': [todoTimed]},
          selectedDate: today,
          focusedDate: today,
          stale: true,
        ),
        AgendaState(
          status: LoadStatus.ready,
          events: {'ag1': evMorning, 'ag2': evAllDay},
          todos: {
            '_inbox': [todoTimed],
            'kerja': [parentWithSub],
          },
          selectedDate: today,
          focusedDate: today,
          connected: true,
          stale: false,
        ),
      ],
    );

    blocTest<AgendaCubit, AgendaState>(
      'load emits failed when nothing is cached and both fetches fail',
      setUp: () {
        when(() => agendaRepo.fetch()).thenAnswer((_) async => null);
        when(() => todoRepo.fetch()).thenAnswer((_) async => null);
        when(() => calendarRepo.connected()).thenAnswer((_) async => false);
      },
      build: buildCubit,
      act: (c) => c.load(),
      expect: () => [
        AgendaState(
          status: LoadStatus.failed,
          selectedDate: today,
          focusedDate: today,
          connected: false,
        ),
      ],
    );

    test('entriesFor merges events + top-level and 1-level subtask todos sorted all-day first then chronological', () async {
      final c = buildCubit();
      await c.load();

      final entries = c.state.entriesFor(today);
      expect(entries.map((e) => e.title).toList(), [
        'Acara seharian', // all-day A
        'Beli materai',   // all-day B (subtask)
        'Meeting pagi',   // 05:00
        'Bayar listrik',  // 09:00
      ]);
      expect(entries[1].listName, 'kerja');
      expect(entries[1].path, ['Urus dokumen', 'Beli materai']);

      expect(c.state.markersFor(today), (hasEvent: true, hasTodo: true));
      expect(c.state.markersFor(DateTime(2026, 12, 9)), (hasEvent: false, hasTodo: false));
      await c.close();
    });

    test('selectDate, changeFocused, toggleView (month/week), and jumpToday update state', () async {
      final c = buildCubit();
      final d = DateTime(2026, 12, 15, 14, 20);
      c.selectDate(d);
      expect(c.state.selectedDate, DateTime(2026, 12, 15));
      expect(c.state.focusedDate, DateTime(2026, 12, 15));

      c.changeFocused(DateTime(2027, 1, 10));
      expect(c.state.focusedDate, DateTime(2027, 1, 10));
      expect(c.state.selectedDate, DateTime(2026, 12, 15));

      expect(c.state.view, AgendaCalendarView.month);
      c.toggleView();
      expect(c.state.view, AgendaCalendarView.week);
      c.toggleView();
      expect(c.state.view, AgendaCalendarView.month);

      c.jumpToday();
      expect(c.state.selectedDate, today);
      expect(c.state.focusedDate, today);
      await c.close();
    });

    test('saveEvent adds and edits optimistically, captures server gcalId, and rolls back on failure', () async {
      final c = buildCubit();
      await c.load();

      when(() => agendaRepo.save(any(), any())).thenAnswer((inv) async {
        final ev = inv.positionalArguments[1] as AgendaEvent;
        return ev.copyWith(gcalId: 'gc_new', gcalHash: 'hash1');
      });

      final added = await c.saveEvent(
        title: ' Makan siang ',
        start: DateTime(2026, 12, 2, 12, 0),
        location: 'Warteg',
      );
      expect(added, isTrue);
      expect(c.state.message, AgendaMessage.saved);
      final newId = c.state.events.keys.firstWhere((k) => k != 'ag1' && k != 'ag2');
      expect(c.state.events[newId]?.title, 'Makan siang');
      expect(c.state.events[newId]?.end, DateTime(2026, 12, 2, 13, 0));
      expect(c.state.events[newId]?.gcalId, 'gc_new');

      // Edit preserves gcalId and updates title
      final edited = await c.saveEvent(
        id: newId,
        title: 'Makan malam',
        start: DateTime(2026, 12, 2, 19, 0),
      );
      expect(edited, isTrue);
      expect(c.state.events[newId]?.title, 'Makan malam');
      expect(c.state.events[newId]?.gcalId, 'gc_new');

      // Failed save rolls back
      when(() => agendaRepo.save(any(), any())).thenAnswer((_) async => null);
      final failed = await c.saveEvent(
        id: newId,
        title: 'Gagal ubah',
        start: DateTime(2026, 12, 2, 20, 0),
      );
      expect(failed, isFalse);
      expect(c.state.events[newId]?.title, 'Makan malam');
      expect(c.state.message, AgendaMessage.saveFailed);
      await c.close();
    });

    test('deleteEvent removes optimistically and rolls back on failure', () async {
      final c = buildCubit();
      await c.load();

      when(() => agendaRepo.delete('ag1')).thenAnswer((_) async => false);
      expect(await c.deleteEvent('ag1'), isFalse);
      expect(c.state.events.containsKey('ag1'), isTrue);
      expect(c.state.message, AgendaMessage.deleteFailed);

      when(() => agendaRepo.delete('ag1')).thenAnswer((_) async => true);
      expect(await c.deleteEvent('ag1'), isTrue);
      expect(c.state.events.containsKey('ag1'), isFalse);
      expect(c.state.message, AgendaMessage.deleted);
      await c.close();
    });

    test('toggleTodo toggles top-level and subtask items via TodoRepository and rolls back on failure', () async {
      final c = buildCubit();
      await c.load();

      final server = {
        '_inbox': [todoTimed],
        'kerja': [parentWithSub],
      };
      when(() => todoRepo.update(any(), any())).thenAnswer((inv) async {
        final name = inv.positionalArguments[0] as String;
        final fn = inv.positionalArguments[1] as List<TodoItem> Function(List<TodoItem>);
        return server[name] = fn([...?server[name]]);
      });

      expect(await c.toggleTodo('kerja', const ['Urus dokumen', 'Beli materai']), isTrue);
      expect(c.state.todos['kerja']!.single.children.single.done, isTrue);

      when(() => todoRepo.update(any(), any())).thenAnswer((_) async => null);
      expect(await c.toggleTodo('_inbox', const ['Bayar listrik']), isFalse);
      expect(c.state.todos['_inbox']!.single.done, isFalse);
      expect(c.state.message, AgendaMessage.saveFailed);
      await c.close();
    });

    test('a check-off does not flash back while the repository re-reads the old list before saving', () async {
      final todoChanges = StreamController<void>.broadcast();
      when(() => todoRepo.changes).thenAnswer((_) => todoChanges.stream);
      final c = buildCubit();
      await c.load();
      final saving = Completer<List<TodoItem>?>();
      when(() => todoRepo.update(any(), any())).thenAnswer((_) => saving.future);
      final shown = <bool>[];
      final sub = c.stream.listen((s) => shown.add(s.todos['_inbox']!.single.done));

      final toggled = c.toggleTodo('_inbox', const ['Bayar listrik']);
      // the repository's fetch before its save: memory still has the box open
      when(() => todoRepo.snapshot).thenReturn((
        lists: {
          '_inbox': [todoTimed],
          'kerja': [parentWithSub],
        },
        order: const <String>[],
        tags: const <String, String>{},
        meta: const <String, TodoMeta>{},
      ));
      todoChanges.add(null);
      await pumpEventQueue();
      saving.complete([todoTimed.copyWith(done: true)]);
      expect(await toggled, isTrue);

      expect(shown, everyElement(isTrue));
      await sub.cancel();
      await c.close();
      await todoChanges.close();
    });

    test('syncNow handles success (refreshing todos if notesUpdated) and 409 notConnected', () async {
      final c = buildCubit();
      await c.load();

      final syncedEvent = evMorning.copyWith(title: 'Meeting diedit di Google');
      final updatedTodo = todoTimed.copyWith(text: 'Bayar listrik PLN');
      when(() => agendaRepo.syncGoogle()).thenAnswer(
        (_) async => AgendaSyncResult(
          AgendaSyncStatus.ok,
          events: {'ag1': syncedEvent},
          notesUpdated: true,
          syncedAt: 1764549999,
        ),
      );
      when(() => todoRepo.fetch()).thenAnswer((_) async => (lists: {'_inbox': [updatedTodo]}, stale: false));

      await c.syncNow();
      expect(c.state.syncing, isFalse);
      expect(c.state.connected, isTrue);
      expect(c.state.events['ag1']?.title, 'Meeting diedit di Google');
      expect(c.state.todos['_inbox']?.single.text, 'Bayar listrik PLN');
      expect(c.state.lastSync, 1764549999);
      expect(c.state.message, AgendaMessage.synced);

      when(() => agendaRepo.syncGoogle()).thenAnswer(
        (_) async => const AgendaSyncResult(AgendaSyncStatus.notConnected),
      );
      await c.syncNow();
      expect(c.state.syncing, isFalse);
      expect(c.state.connected, isFalse);
      expect(c.state.message, AgendaMessage.notConnected);
      await c.close();
    });

    test('connectGoogle connects and reloads agenda and todos', () async {
      when(() => calendarRepo.connected()).thenAnswer((_) async => false);
      when(() => calendarRepo.connect()).thenAnswer((_) async => true);

      final c = buildCubit();
      await c.load();
      expect(c.state.connected, isFalse);

      expect(await c.connectGoogle(), isTrue);
      expect(c.state.connected, isTrue);
      expect(c.state.message, AgendaMessage.connected);
      await c.close();
    });
  });
}
