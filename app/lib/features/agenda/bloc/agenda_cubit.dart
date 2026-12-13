import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../meds/data/med_days.dart';
import '../../meds/data/medicine.dart';
import '../../meds/data/meds_repository.dart';
import '../../todo/data/todo_item.dart';
import '../../todo/data/todo_repository.dart';
import '../data/agenda_event.dart';
import '../data/agenda_repository.dart';

/// A one-shot note for the user; the page writes it in the user's language.
enum AgendaMessage { saved, deleted, synced, saveFailed, deleteFailed, notConnected, connected, syncFailed, connectFailed }

final _busyCache = Expando<Map<int, bool>>();

class AgendaState extends Equatable {
  const AgendaState({
    this.status = LoadStatus.loading,
    this.events = const {},
    this.todos = const {},
    this.meds = const {},
    required this.selectedDate,
    required this.focusedDate,
    this.connected = false,
    this.lastSync,
    this.syncing = false,
    this.stale = false,
    this.message,
    this.messageId = 0,
  });

  final LoadStatus status;
  final Map<String, AgendaEvent> events;
  final TodoLists todos;

  /// The owner's medicines: each dose of the day is a row of its own, read only (specs/045).
  final Map<String, Medicine> meds;
  final DateTime selectedDate;
  final DateTime focusedDate;
  final bool connected;
  final int? lastSync;
  final bool syncing;
  final bool stale;
  final AgendaMessage? message;
  final int messageId;

  /// Whether anything is on [day]. Cached per state: the week strip asks for nine days on every frame of a swipe.
  bool busyOn(DateTime day) =>
      (_busyCache[this] ??= <int, bool>{})[day.year * 10000 + day.month * 100 + day.day] ??= entriesFor(day).isNotEmpty;

  /// All Agenda events and dated to-do items (top-level + 1-level subtasks) occurring on [day],
  /// sorted all-day first, then chronological by start time, then by title.
  List<AgendaDisplayItem> entriesFor(DateTime day) {
    final target = DateTime(day.year, day.month, day.day);
    final out = <AgendaDisplayItem>[
      for (final e in events.values)
        if (e.occursOn(target)) AgendaDisplayItem.event(e),
      for (final dose in dosesOn(meds, target)) AgendaDisplayItem.dose(dose),
    ];

    for (final entry in todos.entries) {
      final listName = entry.key;
      for (final item in entry.value) {
        if (item.due != null && _sameDay(item.due!, target)) {
          out.add(AgendaDisplayItem.todo(listName: listName, path: [item.text], item: item));
        }
        for (final sub in item.children) {
          if (sub.due != null && _sameDay(sub.due!, target)) {
            out.add(AgendaDisplayItem.todo(listName: listName, path: [item.text, sub.text], item: sub));
          }
        }
      }
    }

    out.sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      if (!a.allDay) {
        final cmp = a.sortMinutesOn(target).compareTo(b.sortMinutesOn(target));
        if (cmp != 0) return cmp;
      }
      final ci = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      return ci != 0 ? ci : a.title.compareTo(b.title);
    });
    return out;
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  AgendaState copyWith({
    LoadStatus? status,
    Map<String, AgendaEvent>? events,
    TodoLists? todos,
    Map<String, Medicine>? meds,
    DateTime? selectedDate,
    DateTime? focusedDate,
    bool? connected,
    int? lastSync,
    bool? syncing,
    bool? stale,
    AgendaMessage? message,
  }) => AgendaState(
    status: status ?? this.status,
    events: events ?? this.events,
    todos: todos ?? this.todos,
    meds: meds ?? this.meds,
    selectedDate: selectedDate ?? this.selectedDate,
    focusedDate: focusedDate ?? this.focusedDate,
    connected: connected ?? this.connected,
    lastSync: lastSync ?? this.lastSync,
    syncing: syncing ?? this.syncing,
    stale: stale ?? this.stale,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [
    status,
    events,
    todos,
    meds,
    selectedDate,
    focusedDate,
    connected,
    lastSync,
    syncing,
    stale,
    message,
    messageId,
  ];
}

class AgendaCubit extends Cubit<AgendaState> {
  AgendaCubit({
    required this._agenda,
    required this._todo,
    required this._calendar,
    this._meds,
    DateTime Function()? clock,

    /// The day to open on (a search result or a reminder); today when null.
    DateTime? initialDate,
  }) : _clock = clock ?? DateTime.now,
       super(_initial(_agenda, _todo, _calendar, _meds, clock ?? DateTime.now, initialDate)) {
    _changesSub = watchChanges(() => _agenda.changes, _syncFromSnapshot);
    _todoSub = watchChanges(() => _todo.changes, _syncFromSnapshot);
    _calendarSub = watchChanges(() => _calendar.changes, _syncFromSnapshot);
    _medsSub = watchChanges(() => _meds?.changes ?? const Stream<void>.empty(), _syncFromSnapshot);
  }

  void _syncFromSnapshot() {
    if (isClosed) return;
    final events = _agenda.snapshot;
    final todos = _todo.snapshot?.lists;
    final meds = _meds?.snapshot?.meds;
    final connected = _calendar.known;
    if (events == null && todos == null && meds == null && connected == null) return;
    emit(
      state.copyWith(
        events: events ?? state.events,
        // a check-off in flight: the repository's re-read before its save still has the old box (it flashed)
        todos: _todoWrites > 0 ? state.todos : todos ?? state.todos,
        meds: meds ?? state.meds,
        connected: connected ?? state.connected,
        status: events != null || todos != null || meds != null ? LoadStatus.ready : state.status,
        stale: false,
        lastSync: _agenda.lastSync ?? state.lastSync,
      ),
    );
  }

  static AgendaState _initial(
    AgendaRepository agenda,
    TodoRepository todo,
    CalendarRepository calendar,
    MedsRepository? meds,
    DateTime Function() clock,
    DateTime? initialDate,
  ) {
    final now = clock();
    final picked = initialDate ?? now;
    final start = DateTime(picked.year, picked.month, picked.day);
    final events = agenda.snapshot;
    final todos = todo.snapshot?.lists;
    final medsNow = meds?.snapshot?.meds;
    final hasAny = events != null || todos != null || medsNow != null;
    return AgendaState(
      status: hasAny ? LoadStatus.ready : LoadStatus.loading,
      events: events ?? const {},
      todos: todos ?? const {},
      meds: medsNow ?? const {},
      selectedDate: start,
      focusedDate: start,
      lastSync: agenda.lastSync,
      connected: calendar.known ?? false,
    );
  }

  final AgendaRepository _agenda;
  final TodoRepository _todo;
  final CalendarRepository _calendar;
  final MedsRepository? _meds;
  final DateTime Function() _clock;
  late final StreamSubscription<void>? _changesSub;
  late final StreamSubscription<void>? _todoSub;
  late final StreamSubscription<void>? _calendarSub;
  late final StreamSubscription<void>? _medsSub;
  int _seq = 0;

  /// Check-offs sent and not yet answered.
  int _todoWrites = 0;

  List<AgendaDisplayItem> entriesFor(DateTime day) => state.entriesFor(day);

  Future<void> load({bool force = false}) async {
    AgendaEvents? cachedEvents;
    TodoLists? cachedTodos;
    // Skip redundant cached() emit when initial state is already seeded from memory snapshot.
    if (!force && state.status != LoadStatus.ready) {
      (cachedEvents, cachedTodos) = await (_agenda.cached(), _todo.cached()).wait;
      if (!isClosed && (cachedEvents != null || cachedTodos != null)) {
        emit(
          state.copyWith(
            events: cachedEvents ?? state.events,
            todos: cachedTodos ?? state.todos,
            status: LoadStatus.ready,
            stale: true,
          ),
        );
      }
    }

    Future<bool> checkConnected() async {
      try {
        return await (force ? _calendar.connected(force: true) : _calendar.connected());
      } catch (_) {
        return false;
      }
    }

    final medsRepo = _meds;
    final (freshEvents, freshTodos, freshMeds, isConnected) = await (
      force ? _agenda.fetch(force: true) : _agenda.fetch(),
      force ? _todo.fetch(force: true) : _todo.fetch(),
      medsRepo == null
          ? Future<({MedsData data, bool stale})?>.value(null)
          : (force ? medsRepo.fetch(force: true) : medsRepo.fetch()),
      checkConnected(),
    ).wait;
    if (isClosed) return;

    if (freshEvents == null && freshTodos == null) {
      final hasData = cachedEvents != null || cachedTodos != null || state.events.isNotEmpty || state.todos.isNotEmpty;
      emit(
        state.copyWith(
          status: hasData ? LoadStatus.ready : LoadStatus.failed,
          stale: hasData,
          connected: isConnected,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        events: freshEvents?.events ?? state.events,
        todos: freshTodos?.lists ?? state.todos,
        meds: freshMeds?.data.meds ?? state.meds,
        status: LoadStatus.ready,
        stale: freshEvents?.stale ?? freshTodos?.stale ?? freshMeds?.stale ?? true,
        connected: isConnected,
        lastSync: _agenda.lastSync ?? state.lastSync,
      ),
    );
  }

  void selectDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    emit(state.copyWith(selectedDate: d, focusedDate: d));
  }

  void changeFocused(DateTime date) {
    emit(state.copyWith(focusedDate: DateTime(date.year, date.month, date.day)));
  }

  void jumpToday() {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    emit(state.copyWith(selectedDate: today, focusedDate: today));
  }

  Future<bool> saveEvent({
    String? id,
    required String title,
    required DateTime start,
    DateTime? end,
    bool allDay = false,
    String desc = '',
    String location = '',
    int? notifyMinutesBefore,
    List<String>? recurrence,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) return false;

    final now = _clock();
    final eventId = id ?? 'ag${now.millisecondsSinceEpoch}${_seq == 0 ? '' : '_$_seq'}';
    if (id == null) _seq++;

    final DateTime startDt;
    final DateTime endDt;
    if (allDay) {
      startDt = DateTime(start.year, start.month, start.day);
      final eDay = end == null ? null : DateTime(end.year, end.month, end.day);
      endDt = (eDay != null && eDay.isAfter(startDt)) ? eDay : DateTime(startDt.year, startDt.month, startDt.day + 1);
    } else {
      startDt = DateTime(start.year, start.month, start.day, start.hour, start.minute);
      final eNorm = end == null ? null : DateTime(end.year, end.month, end.day, end.hour, end.minute);
      endDt = (eNorm != null && eNorm.isAfter(startDt)) ? eNorm : startDt.add(const Duration(hours: 1));
    }

    final existing = id != null ? state.events[id] : null;
    final event = AgendaEvent(
      id: eventId,
      title: trimmedTitle,
      start: startDt,
      end: endDt,
      allDay: allDay,
      location: location.trim(),
      desc: desc.trim(),
      notifyMinutesBefore: notifyMinutesBefore,
      gcalId: existing?.gcalId,
      gcalHash: existing?.gcalHash,
      recurrence: recurrence ?? existing?.recurrence ?? const [],
      updated: now.millisecondsSinceEpoch ~/ 1000,
      done: existing?.done ?? false,
    );

    final hadPrev = state.events.containsKey(eventId);
    final prevEvent = state.events[eventId];
    emit(state.copyWith(events: {...state.events, eventId: event}));

    final saved = await _agenda.save(eventId, event);
    if (isClosed) return saved != null;

    if (saved == null) {
      final rolledBack = {...state.events};
      if (hadPrev && prevEvent != null) {
        rolledBack[eventId] = prevEvent;
      } else {
        rolledBack.remove(eventId);
      }
      emit(state.copyWith(events: rolledBack, message: AgendaMessage.saveFailed));
      return false;
    }

    emit(state.copyWith(events: {...state.events, eventId: saved}, message: AgendaMessage.saved));
    return true;
  }

  /// Checks an event off or back on (Sora-only), at once; put back if the save fails.
  Future<bool> toggleEvent(String id) async {
    final prev = state.events[id];
    if (prev == null) return false;
    final next = prev.copyWith(done: !prev.done, updated: _clock().millisecondsSinceEpoch ~/ 1000);
    emit(state.copyWith(events: {...state.events, id: next}));
    final saved = await _agenda.save(id, next);
    if (isClosed) return saved != null;
    if (saved == null) {
      emit(state.copyWith(events: {...state.events, id: prev}, message: AgendaMessage.saveFailed));
      return false;
    }
    emit(state.copyWith(events: {...state.events, id: saved}));
    return true;
  }

  Future<bool> deleteEvent(String id) async {
    final prevEvent = state.events[id];
    if (prevEvent == null) return false;

    emit(state.copyWith(events: {...state.events}..remove(id)));

    final ok = await _agenda.delete(id);
    if (isClosed) return ok;

    if (!ok) {
      emit(state.copyWith(events: {...state.events, id: prevEvent}, message: AgendaMessage.deleteFailed));
      return false;
    }

    emit(state.copyWith(message: AgendaMessage.deleted));
    return true;
  }

  Future<bool> toggleTodo(String listName, List<String> path) async {
    final prevList = state.todos[listName];
    if (prevList == null || path.isEmpty) return false;

    final optimistic = _toggleAt(prevList, path);
    emit(state.copyWith(todos: {...state.todos, listName: optimistic}));

    _todoWrites++;
    final List<TodoItem>? saved;
    try {
      saved = await _todo.update(listName, (items) => _toggleAt(items, path));
    } finally {
      _todoWrites--;
    }
    if (isClosed) return saved != null;

    if (saved == null) {
      emit(state.copyWith(todos: {...state.todos, listName: prevList}, message: AgendaMessage.saveFailed));
      return false;
    }

    emit(state.copyWith(todos: {...state.todos, listName: saved}));
    return true;
  }

  static List<TodoItem> _toggleAt(List<TodoItem> items, List<String> path) {
    if (path.isEmpty) return items;
    return [
      for (final i in items)
        if (i.text != path.first)
          i
        else if (path.length == 1)
          i.copyWith(done: !i.done)
        else
          i.copyWith(children: _toggleAt(i.children, path.sublist(1))),
    ];
  }

  Future<void> syncNow() async {
    if (state.syncing) return;
    emit(state.copyWith(syncing: true));

    final res = await _agenda.syncGoogle();
    if (isClosed) return;

    switch (res.status) {
      case AgendaSyncStatus.ok:
        TodoLists? nextTodos;
        if (res.notesUpdated) {
          nextTodos = (await _todo.fetch())?.lists;
          if (isClosed) return;
        }
        emit(
          state.copyWith(
            syncing: false,
            connected: true,
            events: res.events ?? state.events,
            todos: nextTodos ?? state.todos,
            lastSync: res.syncedAt ?? (_clock().millisecondsSinceEpoch ~/ 1000),
            stale: false,
            message: AgendaMessage.synced,
          ),
        );
      case AgendaSyncStatus.notConnected:
        emit(state.copyWith(syncing: false, connected: false, message: AgendaMessage.notConnected));
      case AgendaSyncStatus.failed:
        emit(state.copyWith(syncing: false, message: AgendaMessage.syncFailed));
    }
  }

  Future<bool> connectGoogle() async {
    final ok = await _calendar.connect();
    if (isClosed) return ok;
    if (!ok) {
      emit(state.copyWith(message: AgendaMessage.connectFailed));
      return false;
    }

    final (freshEvents, freshTodos) = await (_agenda.fetch(), _todo.fetch()).wait;
    if (isClosed) return true;

    emit(
      state.copyWith(
        connected: true,
        events: freshEvents?.events ?? state.events,
        todos: freshTodos?.lists ?? state.todos,
        stale: freshEvents?.stale ?? state.stale,
        lastSync: _agenda.lastSync ?? state.lastSync,
        message: AgendaMessage.connected,
      ),
    );
    return true;
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    _todoSub?.cancel();
    _calendarSub?.cancel();
    _medsSub?.cancel();
    return super.close();
  }
}
