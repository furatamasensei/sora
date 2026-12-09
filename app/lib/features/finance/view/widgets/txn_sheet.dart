// Adding or editing a record by hand: amount first, a description that suggests its category as it is typed, and the
// rest one tap away. Saving closes at once (the page shows the record before the server answers).

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/categories.dart';
import '../../data/txn.dart';
import 'charts.dart' show dayLabel;
import 'money.dart';

/// Opens the sheet for a new record (`id` null) or an existing one.
Future<void> openTxnSheet(
  BuildContext context,
  FinanceCubit cubit, {
  String? id,
  Future<Uint8List?> Function(String att)? receipt,
}) {
  // One instance: the sheet's route calls `builder` again on every keyboard frame, and a new widget rebuilt all fields.
  final sheet = _TxnSheet(cubit: cubit, id: id, receipt: receipt);
  return showAdaptiveSheet<void>(context, builder: (_) => sheet);
}

/// Digits shown with dots between thousands as they are typed.
class Thousands extends TextInputFormatter {
  Thousands(this.group);

  /// Groups the digits the way the user's language writes numbers.
  final String Function(int) group;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final digits = now.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final s = group(int.parse(digits));
    return TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
  }
}

class _TxnSheet extends StatefulWidget {
  const _TxnSheet({required this.cubit, this.id, this.receipt});
  final FinanceCubit cubit;
  final String? id;
  final Future<Uint8List?> Function(String att)? receipt;

  @override
  State<_TxnSheet> createState() => _TxnSheetState();
}

class _TxnSheetState extends State<_TxnSheet> {
  late final Txn? _old = widget.id == null ? null : widget.cubit.state.data.txns[widget.id];
  late String _type = _old?.type ?? 'out';
  late final _amount = TextEditingController(
    text: _old == null || _old.amount == 0 ? '' : context.grouped(_old.amount),
  );
  late final _merchant = TextEditingController(text: _old?.merchant ?? '');
  late final _note = TextEditingController(text: _old?.note ?? '');
  late final _tags = TextEditingController(text: _old?.tags.join(', ') ?? '');
  late String _cat = _old?.cat ?? 'Lainnya';
  late bool? _need = _old?.need;
  late String? _method = _old?.method;
  late DateTime _day = _old?.day ?? DateTime.now();

  /// The user chose the category: no guessing over it.
  late bool _picked = _old != null;

  bool get _income => _type == 'in';
  int get _value => int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  @override
  void initState() {
    super.initState();
    _merchant.addListener(_guess);
    _note.addListener(_guess);
  }

  void _guess() {
    if (_picked) return;
    final g = guessCategory('${_merchant.text} ${_note.text}', income: _income, rules: widget.cubit.state.data.rules);
    setState(() {
      _cat = g?.cat ?? 'Lainnya';
      if (g?.need != null) _need = g!.need;
    });
  }

  @override
  void dispose() {
    for (final c in [_amount, _merchant, _note, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _ymd => '${_day.year}-${'${_day.month}'.padLeft(2, '0')}-${'${_day.day}'.padLeft(2, '0')}';

  void _save() {
    if (_value <= 0) return;
    String? clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final tags = [
      for (final t in _tags.text.split(','))
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
    ];
    final base = _old ?? Txn(type: _type, amount: 0, cat: _cat, at: _ymd);
    final t = base.copyWith(
      type: _type,
      amount: _value,
      cat: _cat,
      // keep a time of day already there when the day is unchanged
      at: _old != null && _old.at.startsWith(_ymd) ? _old.at : _ymd,
      need: () => _income ? null : _need,
      merchant: () => clean(_merchant),
      note: () => clean(_note),
      method: () => _method,
      tags: tags,
    );
    Navigator.pop(context);
    if (widget.id == null) {
      // the model double-checks a category the user did not choose
      widget.cubit.add(t, sort: !_picked);
    } else {
      widget.cubit.update(widget.id!, t);
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, title: context.l10n.financeDeleteTxnTitle, body: context.l10n.financeDeleteTxnBody, action: context.l10n.financeDelete)) return;
    if (!mounted) return;
    Navigator.pop(context);
    widget.cubit.delete(widget.id!);
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null) setState(() => _day = d);
  }

  void _showReceipt() => showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder(
        future: widget.receipt!(_old!.att!),
        builder: (_, s) => s.data == null
            ? const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))
            : InteractiveViewer(child: Image.memory(s.data!, cacheWidth: 1440)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cats = _income ? inCats : outCats;
    return KeyboardInset(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: FadedScroll(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(value: 'out', label: Text(context.l10n.financeSpending), icon: const Icon(TablerIcons.arrowUpRight)),
                            ButtonSegment(value: 'in', label: Text(context.l10n.financeIncome), icon: const Icon(TablerIcons.arrowDownLeft)),
                          ],
                          selected: {_type},
                          onSelectionChanged: (s) => setState(() {
                            _type = s.first;
                            if (!cats.contains(_cat) || !_picked) {
                              _picked = false;
                              _guess();
                            }
                          }),
                        ),
                      ),
                      if (widget.id != null)
                        IconButton(
                          tooltip: context.l10n.financeDelete,
                          onPressed: _delete,
                          icon: Icon(TablerIcons.trash, color: t.colorScheme.error),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amount,
                    autofocus: widget.id == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [Thousands(context.grouped)],
                    style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(prefixText: 'Rp ', hintText: '0'),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: _income ? context.l10n.financeFrom : context.l10n.financeStore,
                    child: TextField(
                      controller: _merchant,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.buildingStore)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: context.l10n.financeNote,
                    child: TextField(
                      controller: _note,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.notes)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(context.l10n.financeCategory, style: t.textTheme.labelLarge),
                      if (!_picked && widget.id == null)
                        Tooltip(
                          message: context.l10n.financeGuessInfo,
                          triggerMode: TooltipTriggerMode.tap,
                          child: const Padding(padding: EdgeInsets.all(4), child: Icon(TablerIcons.infoCircle, size: 16)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in cats)
                        ChoiceChip(
                          avatar: Icon(catIcon(c), size: 16, color: catColor(c)),
                          label: Text(catLabel(context, c)),
                          selected: _cat == c,
                          onSelected: (_) => setState(() {
                            _cat = c;
                            _picked = true;
                          }),
                        ),
                    ],
                  ),
                  if (!_income) ...[
                    const SizedBox(height: 16),
                    SegmentedButton<bool?>(
                      showSelectedIcon: false,
                      emptySelectionAllowed: true,
                      segments: [
                        ButtonSegment(value: true, label: Text(context.l10n.financeNeed)),
                        ButtonSegment(value: false, label: Text(context.l10n.financeWant)),
                      ],
                      selected: {?_need},
                      onSelectionChanged: (s) => setState(() => _need = s.firstOrNull),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(TablerIcons.calendar, size: 16),
                        label: Text(dayLabel(context, _day)),
                        onPressed: _pickDay,
                      ),
                      for (final e in methods.entries)
                        ChoiceChip(
                          label: Text(methodLabel(context, e.key)),
                          selected: _method == e.key,
                          onSelected: (on) => setState(() => _method = on ? e.key : null),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LabeledField(
                    label: context.l10n.financeTagsHint,
                    child: TextField(
                      controller: _tags,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.tag)),
                    ),
                  ),
                  if (_old?.items.isNotEmpty ?? false) ...[
                    const SizedBox(height: 16),
                    Text(context.l10n.financeReceiptItems, style: t.textTheme.labelLarge),
                    for (final i in _old!.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            if (i.cat != null) Icon(catIcon(i.cat!), size: 14, color: catColor(i.cat!)),
                            const SizedBox(width: 8),
                            Expanded(child: Text('${i.qty == 1 ? '' : '${i.qty}× '}${i.name}', style: t.textTheme.bodySmall)),
                            Text(context.money(i.price), style: t.textTheme.bodySmall),
                          ],
                        ),
                      ),
                  ],
                  if (_old?.att != null && widget.receipt != null)
                    TextButton.icon(
                      onPressed: _showReceipt,
                      icon: const Icon(TablerIcons.receipt),
                      label: Text(context.l10n.financeViewReceipt),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _value > 0 ? _save : null, child: Text(context.l10n.financeSave)),
            ),
          ),
        ],
      ),
    );
  }
}
