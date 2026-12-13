import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/automations/data/automations_repository.dart';

import '../../support/fake_server.dart';

Map<String, Object?> row({
  String id = 'a-1',
  String name = 'Ringkasan pagi',
  String kind = 'daily',
  int minute = 420,
  List<int> days = const [],
  bool enabled = true,
  String? lastStatus = 'ok',
  String? lastSummary = 'Hari ini ada 2 acara.',
}) => {
  'id': id,
  'name': name,
  'prompt': 'ringkas agenda hari ini',
  'kind': kind,
  'minute': minute,
  'days': days,
  'tz_offset': 25200,
  'enabled': enabled,
  'next_run': 1796256000,
  'last_run': 1796250000,
  'last_status': lastStatus,
  'last_summary': lastSummary,
};

void main() {
  test('reads the schedule and the last result', () async {
    final api = apiOn(
      ScriptedServer((m, path, _) {
        expect(path, '/automations');
        return (
          200,
          {
            'automations': [row(kind: 'weekly', minute: 1020, days: [1, 5])],
          },
        );
      }),
    );
    final repo = AutomationsRepository(api);
    final list = await repo.load();

    final a = list!.single;
    expect(a.schedule.kind, AutomationKind.weekly);
    expect(a.schedule.days, [1, 5]);
    expect(a.schedule.minuteOfDay, 1020);
    expect(a.schedule.hour, 17);
    expect(a.lastStatus, 'ok');
    expect(a.lastSummary, 'Hari ini ada 2 acara.');
    expect(a.nextRun, 1796256000);
    expect(repo.snapshot, isNotNull);
  });

  test('creates with the picked days and the device time zone', () async {
    Object? sent;
    final api = apiOn(
      ScriptedServer((m, path, body) {
        sent = body;
        return (200, row());
      }),
    );
    final repo = AutomationsRepository(api);
    final r = await repo.create(
      name: 'Rekap bulanan',
      prompt: 'rekap pengeluaran',
      schedule: const AutomationSchedule(kind: AutomationKind.monthly, minuteOfDay: 480, days: [1]),
      enabled: true,
    );

    expect(r.ok, isTrue);
    final body = sent! as Map;
    expect(body['kind'], 'monthly');
    expect(body['minute'], 480);
    expect(body['days'], [1]);
    expect(body['enabled'], true);
    expect(body['tz_offset'], DateTime.now().timeZoneOffset.inSeconds);
  });

  test('turns one off by sending the whole automation back', () async {
    late Object? sent;
    final api = apiOn(
      ScriptedServer((m, path, body) {
        // the load first reads the list
        if (m == 'GET' && path == '/automations') {
          return (
            200,
            {
              'automations': [row()],
            },
          );
        }
        expect(m, 'PUT');
        expect(path, '/automations/a-1');
        sent = body;
        return (200, row(enabled: false));
      }),
    );
    final repo = AutomationsRepository(api);
    await repo.load();
    final a = repo.snapshot!.single;
    final r = await repo.update(a.id, name: a.name, prompt: a.prompt, schedule: a.schedule, enabled: false);

    expect(r.ok, isTrue);
    expect((sent! as Map)['enabled'], false);
  });

  test('the inbox lists the newest runs', () async {
    final api = apiOn(
      ScriptedServer((m, path, _) {
        expect(path, '/automations/runs');
        return (
          200,
          {
            'runs': [
              {'id': 'r-1', 'automation_id': 'a-1', 'name': 'Ringkasan pagi', 'at': 20, 'status': 'ok', 'summary': 'Hari ini kosong.'},
              {'id': 'r-2', 'automation_id': 'a-1', 'name': 'Ringkasan pagi', 'at': 10, 'status': 'skipped', 'summary': 'Kuota habis.'},
            ],
          },
        );
      }),
    );
    final runs = await AutomationsRepository(api).runs();

    expect(runs!.map((r) => r.status), ['ok', 'skipped']);
    expect(runs.first.summary, 'Hari ini kosong.');
  });

  test('an offline load keeps the last good list', () async {
    var offline = false;
    final api = apiOn(
      ScriptedServer((m, path, _) {
        if (offline) throw Exception('offline');
        return (
          200,
          {
            'automations': [row()],
          },
        );
      }),
    );
    final repo = AutomationsRepository(api);
    await repo.prefetch();
    expect(repo.snapshot, hasLength(1));

    offline = true;
    expect(await repo.load(cachedOnly: true), hasLength(1));
    expect(repo.snapshot, hasLength(1));
  });
}
