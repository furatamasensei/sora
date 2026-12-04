// A debt by hand: the form to add or edit one, and its detail (what is left, payments, record a payment, settle,
// delete). Saving closes at once; the page shows the change before the server answers.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../assistant/bloc/engine_cubit.dart';
import '../../../reminders/reminder_permission.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/debt.dart';
import 'charts.dart' show dayLabel;
import 'money.dart';
import 'txn_sheet.dart' show Thousands;

String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
int _digits(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

Future<void> _sheet(BuildContext context, Widget sheet) => showAdaptiveSheet<void>(context, builder: (_) => sheet);

/// The form for a new debt (`id` null) or an existing one.
Future<void> openDebtSheet(BuildContext context, FinanceCubit cubit, {String? id}) =>
    _sheet(context, _DebtForm(cubit: cubit, id: id));

/// One debt: what is left, its payments, and what can be done with it.
Future<void> openDebtDetail(BuildContext context, FinanceCubit cubit, String id) => _sheet(
  context,
  BlocProvider.value(
    value: cubit,
    child: _DebtDetail(id: id),
  ),
);

class _DebtForm extends StatefulWidget {
  const _DebtForm({required this.cubit, this.id});
  final FinanceCubit cubit;
  final String? id;

  @override
  State<_DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends State<_DebtForm> {
  late final Debt? _old = widget.id == null ? null : widget.cubit.state.data.debts[widget.id];
  late String _dir = _old?.dir ?? 'piutang';
  late final _amount = TextEditingController(text: _old == null ? '' : context.grouped(_old.amount));
  late final _who = TextEditingController(text: _old?.who ?? '');
  late final _note = TextEditingController(text: _old?.note ?? '');
  late DateTime _day = DateTime.tryParse(_old?.at ?? '') ?? DateTime.now();
  late DateTime? _due = _old?.due == null ? null : DateTime.tryParse(_old!.due!);
  String? _error;

  @override
  void dispose() {
    for (final c in [_amount, _who, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final who = _who.text.trim();
    if (who.isEmpty || _digits(_amount) <= 0) {
      setState(() => _error = context.l10n.financeDebtFormError);
      return;
    }
    final d = (_old ?? Debt(who: who, dir: _dir, amount: 0, at: _ymd(_day))).copyWith(
      who: who,
      dir: _dir,
      amount: _digits(_amount),
      at: _ymd(_day),
      due: () => _due == null ? null : _ymd(_due!),
      note: () => _note.text.trim().isEmpty ? null : _note.text.trim(),
    );
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final engine = context.read<EngineCubit>().engine;
    if (widget.id == null) {
      Navigator.pop(context);
      if (d.due != null) askReminderNotification(engine, messenger, l10n);
      await widget.cubit.addDebt(d);
      return;
    }
    final err = await widget.cubit.editDebt(widget.id!, d);
    if (!mounted) return;
    if (err != null) return setState(() => _error = err);
    Navigator.pop(context);
    if (d.due != null) askReminderNotification(engine, messenger, l10n);
  }

  Future<DateTime?> _pick(DateTime initial) => showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime.now().add(const Duration(days: 3650)),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return KeyboardInset(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: FadedScroll(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'piutang', label: Text(context.l10n.financeDebtOwedToMe)),
                      ButtonSegment(value: 'hutang', label: Text(context.l10n.financeDebtIOwe)),
                    ],
                    selected: {_dir},
                    // a debt with payments keeps its direction (they were money in or out that way)
                    onSelectionChanged: (_old?.pays.isNotEmpty ?? false) ? null : (s) => setState(() => _dir = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amount,
                    autofocus: widget.id == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [Thousands(context.grouped)],
                    style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(prefixText: 'Rp ', hintText: '0'),
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: context.l10n.financeName,
                    child: TextField(
                      controller: _who,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.user)),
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(TablerIcons.calendar, size: 16),
                        label: Text(dayLabel(context, _day)),
                        onPressed: () async {
                          final d = await _pick(_day);
                          if (d != null) setState(() => _day = d);
                        },
                      ),
                      InputChip(
                        avatar: const Icon(TablerIcons.calendarDue, size: 16),
                        label: Text(_due == null ? context.l10n.financeDue : context.l10n.financeDueOn(dayLabel(context, _due!))),
                        onPressed: () async {
                          final d = await _pick(_due ?? DateTime.now().add(const Duration(days: 7)));
                          if (d != null) setState(() => _due = d);
                        },
                        onDeleted: _due == null ? null : () => setState(() => _due = null),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: t.colorScheme.error)),
                  const SizedBox(height: 8),
                ],
                FilledButton(onPressed: _save, child: Text(context.l10n.financeSave)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DebtDetail extends StatefulWidget {
  const _DebtDetail({required this.id});
  final String id;

  @override
  State<_DebtDetail> createState() => _DebtDetailState();
}

class _DebtDetailState extends State<_DebtDetail> {
  late final FinanceCubit _cubit = context.read<FinanceCubit>();
  final _pay = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pay.dispose();
    super.dispose();
  }

  Future<void> _record() async {
    final err = await _cubit.payDebt(widget.id, _digits(_pay));
    if (!mounted) return;
    setState(() => _error = err);
    if (err == null) _pay.clear();
  }

  Future<void> _delete(Debt d) async {
    final ok = await confirm(
      context,
      title: context.l10n.financeDeleteDebtTitle(d.who),
      body: context.l10n.financeDeleteDebtBody,
      action: context.l10n.financeDelete,
    );
    if (!ok) return;
    if (!mounted) return;
    Navigator.pop(context);
    await _cubit.deleteDebt(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    final d = context.select((FinanceCubit cb) => cb.state.data.debts[widget.id]);
    if (d == null) return const SizedBox(height: 120);
    return KeyboardInset(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.who, style: t.textTheme.titleLarge),
                      Text(
                        d.owedToMe ? context.l10n.financeOwedToYou : context.l10n.financeYouOwe,
                        style: t.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.financeEdit,
                  icon: const Icon(TablerIcons.pencil),
                  onPressed: () {
                    Navigator.pop(context);
                    openDebtSheet(context, _cubit, id: widget.id);
                  },
                ),
                IconButton(
                  tooltip: context.l10n.financeDelete,
                  icon: Icon(TablerIcons.trash, color: c.error),
                  onPressed: () => _delete(d),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              d.settled ? context.l10n.financeSettled : context.l10n.financeLeft(context.money(d.left)),
              style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              [
                context.l10n.financeOfAmount(
                  context.money(d.amount),
                  dayLabel(context, DateTime.tryParse(d.at) ?? DateTime.now()),
                ),
                if (d.due != null && !d.settled)
                  context.l10n.financeDueDateNote(dayLabel(context, DateTime.tryParse(d.due!) ?? DateTime.now())),
              ].join(' · '),
              style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
            if (d.note?.isNotEmpty ?? false) ...[const SizedBox(height: 8), Text(d.note!)],
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: d.amount == 0 ? 0 : d.paid / d.amount, minHeight: 6),
            ),
            if (!d.settled) ...[
              const SizedBox(height: 20),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: LabeledField(
                      label: context.l10n.financePayment,
                      child: TextField(
                        controller: _pay,
                        keyboardType: TextInputType.number,
                        inputFormatters: [Thousands(context.grouped)],
                        decoration: InputDecoration(prefixText: 'Rp ', errorText: _error),
                        onSubmitted: (_) => _record(),
                      ),
                    ),
                  ),
                  FilledButton.tonal(onPressed: _record, child: Text(context.l10n.financeRecord)),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(TablerIcons.circleCheck),
                label: Text(context.l10n.financeMarkSettled(context.money(d.left))),
                onPressed: () => _cubit.settleDebt(widget.id),
              ),
            ],
            if (d.pays.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(context.l10n.financePayments, style: t.textTheme.labelLarge),
              for (final p in d.pays.reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(TablerIcons.cash),
                  title: Text(context.money(p.amount)),
                  subtitle: Text(dayLabel(context, DateTime.tryParse(p.at) ?? DateTime.now())),
                  trailing: IconButton(
                    tooltip: context.l10n.financeDeletePayment,
                    icon: const Icon(TablerIcons.x, size: 18),
                    onPressed: () => _cubit.deletePayment(widget.id, p.id),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
