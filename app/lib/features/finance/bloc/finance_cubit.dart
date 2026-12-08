import 'dart:async';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../../../l10n/app_localizations.dart';
import '../data/categories.dart';
import '../data/debt.dart';
import '../data/debt_reminders.dart';
import '../data/demo_data.dart';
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

  FinStats stats(DateTime now, {AppLocalizations? l10n, String Function(num)? money}) =>
      FinStats.of(data.txns.values, filter, now, budgets: data.budgets, l10n: l10n, money: money);

  /// Every tag used, for the filter.
  Set<String> get tags => {for (final t in data.txns.values) ...t.tags};

  FinanceState copyWith({
    FinData? data,
    Map<String, Txn>? reading,
    FinFilter? filter,
    LoadStatus? status,
    String? message,
  }) => FinanceState(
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
  /// With `demo` (debug builds), example records are shown among the account's own; changes to them stay on this
  /// phone, so the account never fills with made-up data.
  FinanceCubit(
    this._repo, {
    DateTime Function()? clock,
    bool demo = false,
    Future<void> Function(Map<String, Debt>)? remind,
    AppLocalizations? l10n,
    String Function(num)? money,
  }) : _clock = clock ?? DateTime.now,
       _remind = remind ?? DebtReminders.sync,
       _l10n = l10n ?? lookupAppLocalizations(const Locale('id')),
       _money = money ?? rupiah,
       _demo = demo ? demoFinance((clock ?? DateTime.now)()) : null,
       super(
         FinanceState(
           filter: _repo.filter,
           status: _repo.snapshot == null && !demo ? LoadStatus.loading : LoadStatus.ready,
         ),
       ) {
    emit(state.copyWith(data: _with(_repo.snapshot ?? const FinData())));
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }
  final FinanceRepository _repo;
  StreamSubscription<void>? _changesSub;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final snap = _repo.snapshot;
    if (snap == null) return;
    final mine = {
      for (final id in _unsent)
        if (state.data.txns[id] != null) id: state.data.txns[id]!,
    };
    emit(state.copyWith(data: _with(snap.copyWith(txns: {...snap.txns, ...mine})), status: LoadStatus.ready));
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }
  final DateTime Function() _clock;

  /// The user's texts and money format for the messages this page shows; Indonesian when not given (tests).
  final AppLocalizations _l10n;
  final String Function(num) _money;
  final FinData? _demo;

  /// Schedules the due-date reminders for these debts (the phone's notifications; replaced in tests).
  final Future<void> Function(Map<String, Debt>) _remind;

  /// Edits to example records (null = deleted), kept for this page.
  final _demoEdits = <String, Txn?>{};

  static bool _isDemo(String id) => id.startsWith('demo');

  /// The account's data with the example records (as edited) under it.
  FinData _with(FinData real) {
    final d = _demo;
    if (d == null) return real;
    final ex = {...d.txns};
    _demoEdits.forEach((k, v) => v == null ? ex.remove(k) : ex[k] = v);
    return real.copyWith(txns: {...ex, ...real.txns}, budgets: real.budgets.isEmpty ? d.budgets : real.budgets);
  }

  // The Indonesian texts the default (id) catalogue gives, kept for the tests' plain cubits.
  static String get saveFailed => _id.financeSaveFailed;
  static String get unreadable => _id.financeUnreadableReceipt;
  static String get keptOffline => _id.financeKeptOffline;
  static String get readingReceipt => _id.financeReadingReceipt;
  static final _id = lookupAppLocalizations(const Locale('id'));

  /// The confirmation once the server has a new record.
  String saved(Txn t) => _l10n.financeSaved(txnTitle(t), _money(t.amount));

  /// New records the server has not taken yet (offline): they stay shown and are sent again on the next load or save.
  final _unsent = <String>{};

  /// Receipt photos whose upload has not gone through yet, by record id.
  final _photos = <String, (Uint8List, String)>{};

  DateTime get now => _clock();
  String get today => _ymd(_clock());
  static String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> load({bool force = false}) async {
    FinData? cached;
    if (!force && state.status != LoadStatus.ready) {
      cached = await _repo.cached();
      if (cached != null && !isClosed) emit(state.copyWith(data: _with(cached), status: LoadStatus.ready));
    }
    final fresh = await (force ? _repo.fetch(force: true) : _repo.fetch());
    if (isClosed) return;
    // records still waiting to be sent stay on screen over what the server knows
    final mine = {
      for (final id in _unsent)
        if (state.data.txns[id] != null) id: state.data.txns[id]!,
    };
    emit(
      fresh == null
          ? state.copyWith(status: cached == null && state.data.txns.isEmpty ? LoadStatus.failed : LoadStatus.ready)
          : state.copyWith(
              data: _with(fresh.data.copyWith(txns: {...fresh.data.txns, ...mine})),
              status: LoadStatus.ready,
            ),
    );
    if (fresh != null && !isClosed) unawaited(_remind(state.data.debts));
    await _retry();
  }

  /// Uploads waiting receipt photos and sends waiting records.
  Future<void> _retry() async {
    for (final e in {..._photos}.entries) {
      final att = await _repo.uploadReceipt(e.value.$1, e.value.$2);
      final t = state.data.txns[e.key];
      if (att == null || isClosed) continue;
      _photos.remove(e.key);
      if (t == null) continue;
      _unsent.add(e.key);
      _put(e.key, t.copyWith(att: () => att));
    }
    if (_unsent.isEmpty || isClosed) return;
    final send = {for (final id in _unsent) id: state.data.txns[id]?.toJson()};
    if (await _repo.saveAll(send)) _unsent.removeAll(send.keys);
  }

  void _put(String id, Txn? t) {
    final txns = {...state.data.txns};
    t == null ? txns.remove(id) : txns[id] = t;
    emit(state.copyWith(data: state.data.copyWith(txns: txns)));
  }

  int _n = 0;
  String newId() => 't${_clock().millisecondsSinceEpoch}_${_n++}';
  int get _stamp => _clock().millisecondsSinceEpoch ~/ 1000;

  /// Records `t` at once. With `sort`, the model then picks its category (unless a learned merchant rule applies).
  Future<String> add(Txn t, {bool sort = false}) async {
    final id = newId();
    final rule = state.data.rules[ruleId(t.merchant ?? '')];
    final first = rule != null && (t.income ? inCats : outCats).contains(rule) ? t.copyWith(cat: rule) : t;
    if (await _change({id: first.copyWith(updated: _stamp)}) && !isClosed) emit(state.copyWith(message: saved(first)));
    if (sort && rule == null) unawaited(_sort(id));
    return id;
  }

  Future<void> _sort(String id) async {
    final t = state.data.txns[id];
    if (t == null) return;
    final Txn sorted;
    try {
      sorted = await _repo.classifier.classify(t, rules: state.data.rules);
    } catch (_) {
      return; // the guess already shown stays
    }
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
    await _change(
      {id: t.copyWith(updated: _stamp)},
      rules: teach ? {ruleId(t.merchant!): t.cat} : const {},
      merchant: t.merchant,
    );
  }

  Future<void> delete(String id) => _change({id: null});

  /// A category's monthly budget; 0 removes it.
  Future<void> setBudget(String cat, int amount) async {
    final before = state.data;
    if ((before.budgets[cat] ?? 0) == (amount < 0 ? 0 : amount)) return;
    final budgets = {...before.budgets};
    amount <= 0 ? budgets.remove(cat) : budgets[cat] = amount;
    emit(state.copyWith(data: before.copyWith(budgets: budgets)));
    final ok = await _repo.saveAll({
      budgetId(cat): amount <= 0 ? null : {'budget': true, 'cat': cat, 'amount': amount},
    });
    if (ok || isClosed) return;
    final undo = {...state.data.budgets};
    before.budgets[cat] == null ? undo.remove(cat) : undo[cat] = before.budgets[cat]!;
    emit(
      state.copyWith(
        data: state.data.copyWith(budgets: undo),
        message: _l10n.financeSaveFailed,
      ),
    );
  }

  // --- debts (specs/006-debts): a debt and its mirror money records go in one save ---

  /// "Sisa Rp…": a payment larger than what is left is refused with this.
  // The Indonesian text, kept for the tests' plain cubits.
  static String tooMuch(int left) => _id.financeTooMuch(rupiah(left));

  int _p = 0;
  String _payId() => 'p${_clock().millisecondsSinceEpoch}_${_p++}';

  /// Saves debt `id` as `d` (null deletes it), replacing its mirror records; rolled back when the server refuses.
  Future<bool> _debt(String id, Debt? d) async {
    final before = state.data;
    final old = before.debts[id]?.mirrors(id, _l10n) ?? const <String, Txn>{};
    final mirrors = d?.mirrors(id, _l10n) ?? const <String, Txn>{};
    final txns = {...before.txns}
      ..removeWhere((k, _) => old.containsKey(k))
      ..addAll(mirrors);
    final debts = {...before.debts};
    d == null ? debts.remove(id) : debts[id] = d;
    unawaited(_remind(debts));
    emit(
      state.copyWith(
        data: before.copyWith(txns: txns, debts: debts),
      ),
    );
    final ok = await _repo.saveAll({
      for (final k in old.keys) k: null, // the ones still there are written again below
      id: d?.toJson(),
      for (final e in mirrors.entries) e.key: e.value.toJson(),
    });
    if (ok || isClosed) return ok;
    final undoTxns = {...state.data.txns}
      ..removeWhere((k, _) => mirrors.containsKey(k))
      ..addAll(old);
    final undoDebts = {...state.data.debts};
    before.debts[id] == null ? undoDebts.remove(id) : undoDebts[id] = before.debts[id]!;
    emit(
      state.copyWith(
        data: state.data.copyWith(txns: undoTxns, debts: undoDebts),
        message: _l10n.financeSaveFailed,
      ),
    );
    return false;
  }

  /// A new debt; its id.
  Future<String> addDebt(Debt d) async {
    final id = 'd${_clock().millisecondsSinceEpoch}';
    await _debt(id, d.copyWith(updated: _stamp));
    return id;
  }

  /// A payment on debt `id`; an error to show when it is refused (more than what is left).
  Future<String?> payDebt(String id, int amount, {String? at}) async {
    final d = state.data.debts[id];
    if (d == null) return null;
    if (amount <= 0) return _l10n.financeAmountRequired;
    if (amount > d.left) return _l10n.financeTooMuch(_money(d.left));
    await _debt(
      id,
      d.copyWith(
        pays: [
          ...d.pays,
          Payment(id: _payId(), amount: amount, at: at ?? today),
        ],
        updated: _stamp,
      ),
    );
    return null;
  }

  /// Paid off: a final payment for what is left.
  Future<void> settleDebt(String id) async {
    final d = state.data.debts[id];
    if (d != null && d.left > 0) await payDebt(id, d.left);
  }

  /// An edit; refused when the amount would fall below what was already paid.
  Future<String?> editDebt(String id, Debt d) async {
    if (d.amount < d.paid) return _l10n.financeBelowPaid(_money(d.paid));
    await _debt(id, d.copyWith(updated: _stamp));
    return null;
  }

  Future<void> deleteDebt(String id) => _debt(id, null);

  Future<void> deletePayment(String id, String payId) async {
    final d = state.data.debts[id];
    if (d != null)
      await _debt(
        id,
        d.copyWith(
          pays: [
            for (final p in d.pays)
              if (p.id != payId) p,
          ],
          updated: _stamp,
        ),
      );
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
    emit(state.copyWith(reading: {...state.reading, id: placeholder}, message: _l10n.financeReadingReceipt));
    Future<T?> safe<T>(Future<T?> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null;
      }
    }

    final (att, read) = await (
      safe(() => _repo.uploadReceipt(bytes, mime)),
      safe(() => _repo.classifier.readReceipt(bytes, mime, today: today, rules: state.data.rules)),
    ).wait;
    if (isClosed) return;
    if (att == null) _photos[id] = (bytes, mime); // kept until it uploads
    final t = (read ??
            Txn(type: 'out', amount: 0, cat: 'Lainnya', at: today, src: 'struk', note: _l10n.financeReceiptNote))
        .copyWith(
      att: () => att,
      updated: _stamp,
    );
    emit(state.copyWith(reading: {...state.reading}..remove(id)));
    final ok = await _change({id: t});
    if (isClosed) return;
    if (read == null) {
      emit(state.copyWith(message: _l10n.financeUnreadableReceipt));
    } else if (ok) {
      emit(state.copyWith(message: saved(t)));
    }
  }

  /// Applies `changes` at once and saves them; true when the server took them.
  Future<bool> _change(Map<String, Txn?> changes, {Map<String, String> rules = const {}, String? merchant}) async {
    final was = {for (final k in changes.keys) k: state.data.txns[k]};
    final wasRules = {for (final k in rules.keys) k: state.data.rules[k]};
    final txns = {...state.data.txns};
    changes.forEach((k, v) => v == null ? txns.remove(k) : txns[k] = v);
    emit(
      state.copyWith(
        data: state.data.copyWith(txns: txns, rules: {...state.data.rules, ...rules}),
      ),
    );
    // example records change on this phone only
    for (final k in changes.keys.where(_isDemo)) {
      _demoEdits[k] = changes[k];
    }
    changes = {
      for (final e in changes.entries)
        if (!_isDemo(e.key)) e.key: e.value,
    };
    if (changes.isEmpty && rules.isEmpty) return false;
    final sending = {..._unsent};
    final ok = await _repo.saveAll({
      for (final e in changes.entries) e.key: e.value?.toJson(),
      for (final id in sending) id: ?state.data.txns[id]?.toJson(),
      for (final e in rules.entries) e.key: {'rule': true, 'merchant': merchant!.trim(), 'cat': e.value},
    });
    if (isClosed) return ok;
    if (ok) {
      _unsent.removeAll(sending); // waiting records went with this save
      return true;
    }
    // undo only what this save changed, on top of whatever happened meanwhile; a new record is kept to send later
    final now = {...state.data.txns};
    var kept = false;
    for (final e in changes.entries) {
      if (e.value != null && (was[e.key] == null || _unsent.contains(e.key))) {
        _unsent.add(e.key);
        kept = true;
      } else if (now[e.key] == e.value) {
        was[e.key] == null ? now.remove(e.key) : now[e.key] = was[e.key]!;
      }
    }
    final r = {...state.data.rules};
    wasRules.forEach((k, v) => v == null ? r.remove(k) : r[k] = v);
    emit(
      state.copyWith(
        data: state.data.copyWith(txns: now, rules: r),
        message: kept ? _l10n.financeKeptOffline : _l10n.financeSaveFailed,
      ),
    );
    return false;
  }
}
