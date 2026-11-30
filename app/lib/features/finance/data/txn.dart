import 'package:equatable/equatable.dart';

import 'debt.dart';

/// One line of a receipt.
class TxnItem extends Equatable {
  const TxnItem({required this.name, this.qty = 1, this.price = 0, this.cat});
  final String name;
  final num qty;

  /// The line's total in rupiah.
  final int price;
  final String? cat;

  factory TxnItem.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return TxnItem(
      name: '${m['name'] ?? ''}',
      qty: (m['qty'] as num?) ?? 1,
      price: (m['price'] as num?)?.round() ?? 0,
      cat: m['cat'] as String?,
    );
  }

  Map<String, Object> toJson() => {'name': name, 'qty': qty, 'price': price, 'cat': ?cat};

  @override
  List<Object?> get props => [name, qty, price, cat];
}

/// Income (`in`) or spending (`out`). On the server (`/finance`): `{type, amount, cat, at, sub?, need?, merchant?,
/// note?, method?, tags?, src?, items?, att?, updated?}`; `at` is `YYYY-MM-DD[THH:MM]` local time.
class Txn extends Equatable {
  const Txn({
    required this.type,
    required this.amount,
    required this.cat,
    required this.at,
    this.need,
    this.merchant,
    this.note,
    this.method,
    this.tags = const [],
    this.src = 'manual',
    this.items = const [],
    this.att,
    this.updated = 0,
    this.reading = false,
    this.debt,
  });
  final String type;
  final int amount;
  final String cat;
  final String at;
  final bool? need;
  final String? merchant;
  final String? note;
  final String? method;
  final List<String> tags;

  /// `sora`, `manual` or `struk`.
  final String src;
  final List<TxnItem> items;

  /// The receipt photo's attachment id.
  final String? att;
  final int updated;

  /// A receipt still being read on this phone: shown as a placeholder, never saved.
  final bool reading;

  /// A loan's mirror record: its debt (`d…`) or payment (`d…/p…`) id.
  final String? debt;

  bool get income => type == 'in';
  DateTime get day => DateTime.tryParse(at.length >= 10 ? at.substring(0, 10) : at) ?? DateTime(1970);

  /// The text a guess or a search looks at.
  String get label => [merchant, note].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  factory Txn.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Txn(
      type: m['type'] == 'in' ? 'in' : 'out',
      amount: (m['amount'] as num?)?.round() ?? 0,
      cat: '${m['cat'] ?? 'Lainnya'}',
      at: '${m['at'] ?? ''}',
      need: m['need'] as bool?,
      merchant: m['merchant'] as String?,
      note: m['note'] as String?,
      method: m['method'] as String?,
      tags: [for (final t in (m['tags'] as List?) ?? const []) '$t'],
      src: '${m['src'] ?? 'manual'}',
      items: [for (final i in (m['items'] as List?) ?? const []) TxnItem.fromJson(i)],
      att: m['att'] as String?,
      updated: (m['updated'] as num?)?.toInt() ?? 0,
      debt: m['debt'] as String?,
    );
  }

  Map<String, Object> toJson() => {
    'type': type,
    'amount': amount,
    'cat': cat,
    'at': at,
    if (!income) 'need': ?need,
    if (merchant?.isNotEmpty ?? false) 'merchant': merchant!,
    if (note?.isNotEmpty ?? false) 'note': note!,
    'method': ?method,
    if (tags.isNotEmpty) 'tags': tags,
    'src': src,
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
    'att': ?att,
    'updated': updated,
    'debt': ?debt,
  };

  Txn copyWith({
    String? type,
    int? amount,
    String? cat,
    String? at,
    bool? Function()? need,
    String? Function()? merchant,
    String? Function()? note,
    String? Function()? method,
    List<String>? tags,
    List<TxnItem>? items,
    String? Function()? att,
    int? updated,
    bool? reading,
  }) => Txn(
    type: type ?? this.type,
    amount: amount ?? this.amount,
    cat: cat ?? this.cat,
    at: at ?? this.at,
    need: need == null ? this.need : need(),
    merchant: merchant == null ? this.merchant : merchant(),
    note: note == null ? this.note : note(),
    method: method == null ? this.method : method(),
    tags: tags ?? this.tags,
    src: src,
    items: items ?? this.items,
    att: att == null ? this.att : att(),
    updated: updated ?? this.updated,
    reading: reading ?? this.reading,
    debt: debt,
  );

  @override
  List<Object?> get props => [
    type,
    amount,
    cat,
    at,
    need,
    merchant,
    note,
    method,
    tags,
    src,
    items,
    att,
    updated,
    reading,
    debt,
  ];
}

/// Everything in `/finance`: transactions, monthly budgets (category → rupiah), learned merchant rules
/// (rule id → category) and debts.
class FinData extends Equatable {
  const FinData({this.txns = const {}, this.budgets = const {}, this.rules = const {}, this.debts = const {}});
  final Map<String, Txn> txns;
  final Map<String, int> budgets;
  final Map<String, String> rules;
  final Map<String, Debt> debts;

  /// The same data with some parts replaced (the rest, debts included, kept).
  FinData copyWith({
    Map<String, Txn>? txns,
    Map<String, int>? budgets,
    Map<String, String>? rules,
    Map<String, Debt>? debts,
  }) => FinData(
    txns: txns ?? this.txns,
    budgets: budgets ?? this.budgets,
    rules: rules ?? this.rules,
    debts: debts ?? this.debts,
  );

  factory FinData.fromJson(Object? data) {
    final txns = <String, Txn>{};
    final budgets = <String, int>{};
    final rules = <String, String>{};
    final debts = <String, Debt>{};
    if (data is Map) {
      for (final e in data.entries) {
        final v = e.value;
        if (v is! Map) continue;
        if (v['budget'] == true) {
          budgets['${v['cat']}'] = (v['amount'] as num?)?.round() ?? 0;
        } else if (v['rule'] == true) {
          rules['${e.key}'] = '${v['cat']}';
        } else if (v['debt'] == true) {
          debts['${e.key}'] = Debt.fromJson(v);
        } else if (v['type'] is String) {
          txns['${e.key}'] = Txn.fromJson(v);
        }
      }
    }
    return FinData(txns: txns, budgets: budgets, rules: rules, debts: debts);
  }

  @override
  List<Object?> get props => [txns, budgets, rules, debts];
}

/// The id a category's budget is saved under (as core: `budget_<slug>`).
String budgetId(String cat) =>
    'budget_${cat.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '')}';
