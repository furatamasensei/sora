import 'dart:async';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../data/categories.dart';
import '../data/fin_filter.dart';
import '../data/fin_stats.dart';
import '../data/finance_repository.dart';
import '../data/txn.dart';

class FinanceState extends Equatable {
  const FinanceState({
    this.data = const FinData(),
    this.reading = const {},
    this.filter = const FinFilter(),
    this.status = LoadStatus.loading,
    this.message,
    this.messageId = 0,
  });
  final FinData data;

  /// Receipts being read on this phone, shown as placeholders until they become records.
  final Map<String, Txn> reading;
  final FinFilter filter;
  final LoadStatus status;
  final String? message;
  final int messageId;

  /// Every record, placeholders included.
  Map<String, Txn> get txns => {...data.txns, ...reading};

  FinStats stats(DateTime now) => FinStats.of(data.txns.values, filter, now, budgets: data.budgets);

  /// Every tag used, for the filter.
  Set<String> get tags => {for (final t in data.txns.values) ...t.tags};

  FinanceState copyWith({FinData? data, Map<String, Txn>? reading, FinFilter? filter, LoadStatus? status, String? message}) => FinanceState(
    data: data ?? this.data,
    reading: reading ?? this.reading,
    filter: filter ?? this.filter,
    status: status ?? this.status,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [data, reading, filter, status, message, messageId];
}

/// The finance page: shows what is known at once and saves optimistically (rolled back when the save fails). Sorting
/// by the model and reading receipts happen behind the scenes.
class FinanceCubit extends Cubit<FinanceState> {
  FinanceCubit(this._repo, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(FinanceState(
        data: _repo.snapshot ?? const FinData(),
        filter: _repo.filter,
        status: _repo.snapshot == null ? LoadStatus.loading : LoadStatus.ready,
      ));
  final FinanceRepository _repo;
  final DateTime Function() _clock;

  static const saveFailed = 'Gagal menyimpan ke server';
  static const unreadable = 'Struk belum terbaca, lengkapi manual';

  DateTime get now => _clock();
  String get today => _ymd(_clock());
  static String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> load() async {
    final cached = await _repo.cached();
    if (cached != null && !isClosed) emit(state.copyWith(data: cached, status: LoadStatus.ready));
    final fresh = await _repo.fetch();
    if (isClosed) return;
    emit(fresh == null
        ? state.copyWith(status: cached == null && state.data.txns.isEmpty ? LoadStatus.failed : LoadStatus.ready)
        : state.copyWith(data: fresh.data, status: LoadStatus.ready));
  }

  int _n = 0;
  String newId() => 't${_clock().millisecondsSinceEpoch}_${_n++}';
  int get _stamp => _clock().millisecondsSinceEpoch ~/ 1000;

  /// Records `t` at once. With `sort`, the model then picks its category (unless a learned merchant rule applies).
  Future<String> add(Txn t, {bool sort = false}) async {
    final id = newId();
    final rule = state.data.rules[ruleId(t.merchant ?? '')];
    final first = rule != null && (t.income ? inCats : outCats).contains(rule) ? t.copyWith(cat: rule) : t;
    await _change({id: first.copyWith(updated: _stamp)});
    if (sort && rule == null) unawaited(_sort(id));
    return id;
  }

  Future<void> _sort(String id) async {
    final t = state.data.txns[id];
    if (t == null) return;
    final sorted = await _repo.classifier.classify(t, rules: state.data.rules);
    final now = state.data.txns[id];
    // the user may have changed it meanwhile: then theirs stays
    if (isClosed || now != t || sorted == t) return;
    await _change({id: sorted});
  }

  /// Saves an edit; a new category for a record with a merchant is remembered for that merchant.
  Future<void> update(String id, Txn t) async {
    final old = state.data.txns[id];
    if (old == null || old == t) return;
    final teach = old.cat != t.cat && (t.merchant ?? '').trim().isNotEmpty;
    await _change({id: t.copyWith(updated: _stamp)}, rules: teach ? {ruleId(t.merchant!): t.cat} : const {}, merchant: t.merchant);
  }

  Future<void> delete(String id) => _change({id: null});

  /// A category's monthly budget; 0 removes it.
  Future<void> setBudget(String cat, int amount) async {
    final before = state.data;
    if ((before.budgets[cat] ?? 0) == (amount < 0 ? 0 : amount)) return;
    final budgets = {...before.budgets};
    amount <= 0 ? budgets.remove(cat) : budgets[cat] = amount;
    emit(state.copyWith(data: FinData(txns: before.txns, budgets: budgets, rules: before.rules)));
    final ok = await _repo.saveAll({budgetId(cat): amount <= 0 ? null : {'budget': true, 'cat': cat, 'amount': amount}});
    if (!ok && !isClosed) emit(state.copyWith(data: before, message: saveFailed));
  }

  void setFilter(FinFilter f) {
    emit(state.copyWith(filter: f));
    unawaited(_repo.saveFilter(f));
  }

  /// A receipt photo: a placeholder shows at once, the photo is stored, the model reads it, and the placeholder
  /// becomes the record. Unreadable or offline, it becomes a record to complete by hand, never lost.
  Future<void> addReceipt(Uint8List bytes, String mime) async {
    final id = newId();
    final placeholder = Txn(type: 'out', amount: 0, cat: 'Lainnya', at: today, src: 'struk', reading: true);
    emit(state.copyWith(reading: {...state.reading, id: placeholder}));
    final (att, read) = await (_repo.uploadReceipt(bytes, mime), _repo.classifier.readReceipt(bytes, mime, today: today, rules: state.data.rules)).wait;
    if (isClosed) return;
    final t = (read ?? Txn(type: 'out', amount: 0, cat: 'Lainnya', at: today, src: 'struk', note: 'Struk'))
        .copyWith(att: () => att, updated: _stamp);
    emit(state.copyWith(reading: {...state.reading}..remove(id)));
    await _change({id: t});
    if (read == null && !isClosed) emit(state.copyWith(message: unreadable));
  }

  Future<void> _change(Map<String, Txn?> changes, {Map<String, String> rules = const {}, String? merchant}) async {
    final before = state.data;
    final txns = {...before.txns};
    changes.forEach((k, v) => v == null ? txns.remove(k) : txns[k] = v);
    emit(state.copyWith(data: FinData(txns: txns, budgets: before.budgets, rules: {...before.rules, ...rules})));
    final ok = await _repo.saveAll({
      for (final e in changes.entries) e.key: e.value?.toJson(),
      for (final e in rules.entries) e.key: {'rule': true, 'merchant': merchant!.trim(), 'cat': e.value},
    });
    if (!ok && !isClosed) emit(state.copyWith(data: before, message: saveFailed));
  }
}
