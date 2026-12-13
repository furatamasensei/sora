// Scheduled Sora tasks (Otomasi): the owner writes a prompt and a schedule once, and the server runs it even when
// every device is off. The page reads memory (prefetched at sign-in), then the disk cache, then the network.
import 'dart:async';

import '../../../core/network/api_client.dart';
import '../../assistant/engine/engine_texts.dart';

enum AutomationKind { daily, weekly, monthly }

/// When an automation runs, in the account's own time zone (the server stores the device's UTC offset with it).
class AutomationSchedule {
  const AutomationSchedule({this.kind = AutomationKind.daily, this.minuteOfDay = 420, this.days = const []});

  final AutomationKind kind;

  /// Minutes from local midnight (07:00 = 420).
  final int minuteOfDay;

  /// Weekly: weekdays 0-6 (0 = Sunday); monthly: the day of the month; daily: empty.
  final List<int> days;

  int get hour => minuteOfDay ~/ 60;
  int get minute => minuteOfDay % 60;

  /// The day of the month a monthly schedule runs on (1 when it is not monthly).
  int get day => days.isEmpty ? 1 : days.first;

  AutomationSchedule copyWith({AutomationKind? kind, int? minuteOfDay, List<int>? days}) =>
      AutomationSchedule(kind: kind ?? this.kind, minuteOfDay: minuteOfDay ?? this.minuteOfDay, days: days ?? this.days);

  factory AutomationSchedule.fromJson(Map<String, dynamic> json) => AutomationSchedule(
    kind: AutomationKind.values.firstWhere((k) => k.name == '${json['kind']}', orElse: () => AutomationKind.daily),
    minuteOfDay: (json['minute'] as num?)?.toInt() ?? 0,
    days: [for (final d in (json['days'] as List?) ?? const []) if (d is num) d.toInt()],
  );
}

class Automation {
  const Automation({
    required this.id,
    required this.name,
    required this.prompt,
    required this.schedule,
    required this.tzOffset,
    required this.enabled,
    required this.nextRun,
    this.lastRun,
    this.lastStatus,
    this.lastSummary,
  });

  factory Automation.fromJson(Map<String, dynamic> json) => Automation(
    id: '${json['id']}',
    name: '${json['name']}',
    prompt: '${json['prompt']}',
    schedule: AutomationSchedule.fromJson(json),
    tzOffset: (json['tz_offset'] as num?)?.toInt() ?? 0,
    enabled: json['enabled'] == true,
    nextRun: (json['next_run'] as num?)?.toInt() ?? 0,
    lastRun: (json['last_run'] as num?)?.toInt(),
    lastStatus: json['last_status'] as String?,
    lastSummary: json['last_summary'] as String?,
  );

  /// The same automation switched on or off, as shown before the server answers.
  Automation withEnabled(bool on) => Automation(
    id: id,
    name: name,
    prompt: prompt,
    schedule: schedule,
    tzOffset: tzOffset,
    enabled: on,
    nextRun: nextRun,
    lastRun: lastRun,
    lastStatus: lastStatus,
    lastSummary: lastSummary,
  );

  final String id;
  final String name;
  final String prompt;
  final AutomationSchedule schedule;
  final int tzOffset;
  final bool enabled;

  /// Unix seconds of the next run; 0 while it is off.
  final int nextRun;
  final int? lastRun;

  /// The last result: ok, failed or skipped.
  final String? lastStatus;
  final String? lastSummary;
}

/// One run of an automation, as the automation inbox (and the notifications page) lists it.
class AutomationRun {
  const AutomationRun({
    required this.id,
    required this.automationId,
    required this.name,
    required this.at,
    required this.status,
    required this.summary,
  });

  factory AutomationRun.fromJson(Map<String, dynamic> json) => AutomationRun(
    id: '${json['id']}',
    automationId: '${json['automation_id']}',
    name: '${json['name'] ?? ''}',
    at: (json['at'] as num?)?.toInt() ?? 0,
    status: '${json['status']}',
    summary: '${json['summary'] ?? ''}',
  );

  final String id;
  final String automationId;
  final String name;
  final int at;

  /// ok, failed or skipped.
  final String status;
  final String summary;
}

class AutomationsRepository {
  AutomationsRepository(this._api);

  final ApiClient _api;

  List<Automation>? _memory;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever automations change from a fetch, local write, or Sora event.
  Stream<void> get changes => _changes.stream;

  /// The automations known now (prefetched at sign-in, or the last load), for the page's first frame; null before any.
  List<Automation>? get snapshot => _memory;

  /// The account's automations, or null when the server could not be reached (the cached copy when offline).
  Future<List<Automation>?> load({bool cachedOnly = false, bool force = false}) async {
    final r = await _api.get('/automations', cachedOnly: cachedOnly, force: force);
    if ((r.fromMemory || r.unchanged) && _memory != null) return _memory;
    final items = r.ok ? _parse(r.data) : null;
    if (items != null && (!r.fromCache || _memory == null)) {
      _memory = items;
      if (!cachedOnly && !r.fromCache) _changes.add(null);
    }
    return items;
  }

  /// Warms memory so the page opens with the rows and no loading: the disk cache at once, then the network.
  Future<void> prefetch() async {
    if (_memory == null) await load(cachedOnly: true);
    await load();
  }

  void forget() => _memory = null;

  /// Refreshes automations after Sora finishes creating or editing one through chat tools.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) {
    var pending = false;
    return events.listen((e) {
      if (e.kind == 'tool' && e.text.contains('otomasi')) {
        pending = true;
      } else if ((e.kind == 'changed' && e.text == 'automations') ||
          (e.kind == 'tool_result' && e.text.contains('otomasi'))) {
        pending = false;
        unawaited(load(force: true));
      } else if (e.kind == 'done' && pending) {
        pending = false;
        unawaited(load(force: true));
      }
    });
  }

  Future<ApiResponse> create({
    required String name,
    required String prompt,
    required AutomationSchedule schedule,
    required bool enabled,
  }) => _api.send('POST', '/automations', body: _body(name: name, prompt: prompt, schedule: schedule, enabled: enabled));

  Future<ApiResponse> update(
    String id, {
    required String name,
    required String prompt,
    required AutomationSchedule schedule,
    required bool enabled,
  }) => _api.send('PUT', '/automations/$id', body: _body(name: name, prompt: prompt, schedule: schedule, enabled: enabled));

  Future<ApiResponse> delete(String id) => _api.send('DELETE', '/automations/$id');

  /// Runs it on the server now: the AI call happens in its queue, not on this request.
  Future<ApiResponse> runNow(String id) => _api.send('POST', '/automations/$id/run');

  /// The account's newest runs: the automation inbox the notifications page reads.
  Future<List<AutomationRun>?> runs() async {
    final r = await _api.get('/automations/runs');
    if (!r.ok || r.data is! Map) return null;
    final list = (r.data as Map)['runs'];
    if (list is! List) return null;
    return [for (final r in list) if (r is Map<String, dynamic>) AutomationRun.fromJson(r)];
  }

  Map<String, Object?> _body({
    required String name,
    required String prompt,
    required AutomationSchedule schedule,
    required bool enabled,
  }) => {
    'name': name,
    'prompt': prompt,
    'kind': schedule.kind.name,
    'minute': schedule.minuteOfDay,
    'days': schedule.days,
    'tz_offset': DateTime.now().timeZoneOffset.inSeconds,
    // the server writes its "could not run" lines in this language (specs/043 FR-009)
    'lang': engineTexts.localeName,
    'enabled': enabled,
  };

  static List<Automation>? _parse(Object? data) {
    final list = data is Map ? data['automations'] : null;
    if (list is! List) return null;
    return [for (final a in list) if (a is Map<String, dynamic>) Automation.fromJson(a)];
  }
}
