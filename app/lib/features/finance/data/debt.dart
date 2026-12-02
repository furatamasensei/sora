// A debt between the owner and a person, its payments inside (specs/006-debts/data-model.md). The same shapes as
// Sora's `hutang` tool (core/src/debts.rs): a debt and its mirror money records are always saved together.
import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;

import '../../../l10n/app_localizations.dart';
import 'categories.dart' show loanCat;
import 'txn.dart';

class Payment extends Equatable {
  const Payment({required this.id, required this.amount, required this.at});
  final String id;
  final int amount;
  final String at;

  factory Payment.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Payment(id: '${m['id'] ?? ''}', amount: (m['amount'] as num?)?.round() ?? 0, at: '${m['at'] ?? ''}');
  }

  Map<String, Object> toJson() => {'id': id, 'amount': amount, 'at': at};

  @override
  List<Object?> get props => [id, amount, at];
}

class Debt extends Equatable {
  const Debt({
    required this.who,
    required this.dir,
    required this.amount,
    required this.at,
    this.due,
    this.note,
    this.pays = const [],
    this.updated = 0,
  });

  /// The other person's name.
  final String who;

  /// `piutang`: they owe the owner; `hutang`: the owner owes them.
  final String dir;
  final int amount;
  final String at;
  final String? due;
  final String? note;
  final List<Payment> pays;
  final int updated;

  bool get owedToMe => dir == 'piutang';
  int get paid => pays.fold(0, (s, p) => s + p.amount);
  int get left => amount - paid;
  bool get settled => left <= 0;

  /// Past its due date (`today` as YYYY-MM-DD) with money left.
  bool late(String today) => !settled && due != null && due!.compareTo(today) < 0;

  factory Debt.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Debt(
      who: '${m['who'] ?? ''}',
      dir: m['dir'] == 'hutang' ? 'hutang' : 'piutang',
      amount: (m['amount'] as num?)?.round() ?? 0,
      at: '${m['at'] ?? ''}',
      due: m['due'] as String?,
      note: m['note'] as String?,
      pays: [for (final p in (m['pays'] as List?) ?? const []) Payment.fromJson(p)],
      updated: (m['updated'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object> toJson() => {
    'debt': true,
    'who': who,
    'dir': dir,
    'amount': amount,
    'at': at,
    'due': ?due,
    if (note?.isNotEmpty ?? false) 'note': note!,
    'pays': [for (final p in pays) p.toJson()],
    'updated': updated,
  };

  /// Its mirror money records by id: the loan (`<id>_0`), then each payment (`<id>_<payId>`).
  Map<String, Txn> mirrors(String id, [AppLocalizations? l10n]) {
    final l = l10n ?? lookupAppLocalizations(const Locale('id'));
    Txn t(String type, int amount, String at, String note, String link) =>
        Txn(type: type, amount: amount, cat: loanCat, at: at, merchant: who, note: note, src: 'manual', debt: link);
    return {
      '${id}_0': t(owedToMe ? 'out' : 'in', amount, at, owedToMe ? l.financeDebtLoanTo(who) : l.financeDebtLoanFrom(who), id),
      for (final p in pays)
        '${id}_${p.id}': t(
          owedToMe ? 'in' : 'out',
          p.amount,
          p.at,
          owedToMe ? l.financeDebtPaidMe(who) : l.financeDebtPaidBack(who),
          '$id/${p.id}',
        ),
    };
  }

  Debt copyWith({
    String? who,
    String? dir,
    int? amount,
    String? at,
    String? Function()? due,
    String? Function()? note,
    List<Payment>? pays,
    int? updated,
  }) => Debt(
    who: who ?? this.who,
    dir: dir ?? this.dir,
    amount: amount ?? this.amount,
    at: at ?? this.at,
    due: due == null ? this.due : due(),
    note: note == null ? this.note : note(),
    pays: pays ?? this.pays,
    updated: updated ?? this.updated,
  );

  @override
  List<Object?> get props => [who, dir, amount, at, due, note, pays, updated];
}
