import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../data/med_days.dart';
import '../data/medicine.dart';
import '../data/meds_repository.dart';

/// A one-shot note for the owner; the page writes it in the owner's language.
enum MedsMessage { saved, deleted, saveFailed, deleteFailed }

class MedsState extends Equatable {
  const MedsState({
    this.status = LoadStatus.loading,
    this.meds = const {},
    this.prefs = const MedPrefs(),
    required this.selectedDate,
    required this.focusedDate,
    this.stale = false,
    this.message,
    this.messageId = 0,
  });

  final LoadStatus status;
  final Map<String, Medicine> meds;
  final MedPrefs prefs;
  final DateTime selectedDate;
  final DateTime focusedDate;
  final bool stale;
  final MedsMessage? message;
  final int messageId;

  /// The doses due on [day], by time.
  List<Dose> dosesFor(DateTime day) => dosesOn(meds, day);

  /// The date strip's mark for [day].
  DayMark? markOn(DateTime day, DateTime today) => dayMark(meds, day, today);

  MedsState copyWith({
    LoadStatus? status,
    Map<String, Medicine>? meds,
    MedPrefs? prefs,
    DateTime? selectedDate,
    DateTime? focusedDate,
    bool? stale,
    MedsMessage? message,
  }) => MedsState(
    status: status ?? this.status,
    meds: meds ?? this.meds,
    prefs: prefs ?? this.prefs,
    selectedDate: selectedDate ?? this.selectedDate,
    focusedDate: focusedDate ?? this.focusedDate,
    stale: stale ?? this.stale,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [status, meds, prefs, selectedDate, focusedDate, stale, message, messageId];
}

class MedsCubit extends Cubit<MedsState> {
  MedsCubit({required MedsRepository meds, DateTime Function()? clock, DateTime? initialDate})
    : _repo = meds,
      _clock = clock ?? DateTime.now,
      super(_initial(meds, clock ?? DateTime.now, initialDate)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }

  final MedsRepository _repo;
  final DateTime Function() _clock;
  late final StreamSubscription<void>? _changesSub;

  static MedsState _initial(MedsRepository repo, DateTime Function() clock, DateTime? initialDate) {
    final now = clock();
    final picked = initialDate ?? now;
    final day = DateTime(picked.year, picked.month, picked.day);
    final data = repo.snapshot;
    return MedsState(
      status: data == null ? LoadStatus.loading : LoadStatus.ready,
      meds: data?.meds ?? const {},
      prefs: data?.prefs ?? const MedPrefs(),
      selectedDate: day,
      focusedDate: day,
    );
  }

  void _syncFromSnapshot() {
    if (isClosed) return;
    final data = _repo.snapshot;
    if (data == null) return;
    emit(state.copyWith(meds: data.meds, prefs: data.prefs, status: LoadStatus.ready, stale: false));
  }

  Future<void> load({bool force = false}) async {
    final cached = await _repo.cached();
    if (!isClosed && cached != null) {
      emit(state.copyWith(meds: cached.meds, prefs: cached.prefs, status: LoadStatus.ready, stale: true));
    }
    final fresh = await (force ? _repo.fetch(force: true) : _repo.fetch());
    if (isClosed) return;
    if (fresh == null) {
      final hasData = cached != null || state.meds.isNotEmpty;
      emit(state.copyWith(status: hasData ? LoadStatus.ready : LoadStatus.failed, stale: hasData));
      return;
    }
    emit(state.copyWith(meds: fresh.data.meds, prefs: fresh.data.prefs, status: LoadStatus.ready, stale: fresh.stale));
  }

  void selectDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    emit(state.copyWith(selectedDate: d, focusedDate: d));
  }

  void changeFocused(DateTime date) => emit(state.copyWith(focusedDate: DateTime(date.year, date.month, date.day)));

  void jumpToday() {
    final now = _clock();
    selectDate(DateTime(now.year, now.month, now.day));
  }

  /// Records the dose as taken at the current time, or opens it again; at once, put back if the save fails.
  Future<bool> toggleTaken(Dose dose) async {
    final current = state.meds[dose.medicineId];
    if (current == null) return false;
    final now = _clock();
    final next = dose.taken
        ? current.withoutTaken(dose.date, dose.slot.part)
        : current.withTaken(dose.date, dose.slot.part, medClock(now.hour, now.minute));
    final prev = state.meds;
    emit(state.copyWith(meds: {...prev, current.id: next}));
    final ok = await _repo.save({current.id: next.toJson()});
    if (isClosed) return ok;
    if (!ok) {
      emit(state.copyWith(meds: prev, message: MedsMessage.saveFailed));
      return false;
    }
    return true;
  }

  Future<bool> save(Medicine medicine) async {
    final trimmed = medicine.name.trim();
    if (trimmed.isEmpty) return false;
    final next = medicine.copyWith(name: trimmed, updated: _clock().millisecondsSinceEpoch ~/ 1000);
    final prev = state.meds;
    emit(state.copyWith(meds: {...prev, next.id: next}));
    final ok = await _repo.save({next.id: next.toJson()});
    if (isClosed) return ok;
    if (!ok) {
      emit(state.copyWith(meds: prev, message: MedsMessage.saveFailed));
      return false;
    }
    emit(state.copyWith(message: MedsMessage.saved));
    return true;
  }

  Future<bool> delete(String id) async {
    final prev = state.meds[id];
    if (prev == null) return false;
    emit(state.copyWith(meds: {...state.meds}..remove(id)));
    final ok = await _repo.save({id: null});
    if (isClosed) return ok;
    if (!ok) {
      emit(state.copyWith(meds: {...state.meds, id: prev}, message: MedsMessage.deleteFailed));
      return false;
    }
    emit(state.copyWith(message: MedsMessage.deleted));
    return true;
  }

  Future<bool> setRemind(bool on) => _savePrefs(MedPrefs(remind: on, gcal: state.prefs.gcal));

  Future<bool> setGcal(bool on) => _savePrefs(MedPrefs(remind: state.prefs.remind, gcal: on));

  Future<bool> _savePrefs(MedPrefs next) async {
    final prev = state.prefs;
    emit(state.copyWith(prefs: next));
    final ok = await _repo.save({'_prefs': next.toJson()});
    if (isClosed) return ok;
    if (!ok) emit(state.copyWith(prefs: prev, message: MedsMessage.saveFailed));
    return ok;
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }
}
