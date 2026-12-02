// The Hutang Piutang tab: what others owe the owner and what the owner owes, then each open debt (late ones
// first), then the settled ones. Tapping a debt opens it (payments, settle, edit, delete).
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/debt.dart';
import 'charts.dart' show dayLabel;
import 'debt_sheet.dart';
import 'money.dart';

class DebtsTab extends StatelessWidget {
  const DebtsTab({super.key, required this.cubit, required this.debts, required this.today});
  final FinanceCubit cubit;
  final Map<String, Debt> debts;

  /// YYYY-MM-DD, for late debts.
  final String today;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final open = debts.entries.where((e) => !e.value.settled).toList()
      ..sort((a, b) {
        final late = (b.value.late(today) ? 1 : 0) - (a.value.late(today) ? 1 : 0);
        if (late != 0) return late;
        return (a.value.due ?? '9999').compareTo(b.value.due ?? '9999');
      });
    final settled = debts.entries.where((e) => e.value.settled).toList()
      ..sort((a, b) => b.value.updated.compareTo(a.value.updated));
    int total(String dir) => open.where((e) => e.value.dir == dir).fold(0, (s, e) => s + e.value.left);
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Expanded(
                child: _Total(label: context.l10n.financeDebtsTotalOwed, value: total('piutang')),
              ),
              Expanded(
                child: _Total(label: context.l10n.financeDebtsTotalOwe, value: total('hutang')),
              ),
            ],
          ),
        ),
      ),
      if (debts.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            context.l10n.financeDebtsEmpty,
            textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ),
      for (final e in open) _DebtRow(id: e.key, d: e.value, today: today, cubit: cubit),
      if (settled.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(context.l10n.financeDebtsSettledTitle, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ),
      for (final e in settled) _DebtRow(id: e.key, d: e.value, today: today, cubit: cubit),
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96), // clear of the + button
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i],
    );
  }
}

class _DebtRow extends StatelessWidget {
  const _DebtRow({required this.id, required this.d, required this.today, required this.cubit});
  final String id;
  final Debt d;
  final String today;
  final FinanceCubit cubit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    final due = d.due == null ? null : DateTime.tryParse(d.due!);
    final late = d.late(today);
    final sub = [
      d.owedToMe ? context.l10n.financeOwedToYou : context.l10n.financeYouOwe,
      if (d.settled)
        context.l10n.financeSettledLower
      else if (due != null)
        late ? context.l10n.financeLate(dayLabel(context, due)) : context.l10n.financeDueDateNote(dayLabel(context, due)),
    ].join(' · ');
    return ListTile(
      onTap: () => openDebtDetail(context, cubit, id),
      leading: CircleAvatar(
        backgroundColor: d.owedToMe ? c.secondaryContainer : c.tertiaryContainer,
        foregroundColor: d.owedToMe ? c.onSecondaryContainer : c.onTertiaryContainer,
        child: Text(d.who.isEmpty ? '?' : d.who.characters.first.toUpperCase()),
      ),
      title: Text(d.who, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(sub, style: late ? TextStyle(color: c.error) : null),
          if (!d.settled && d.paid > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: d.paid / d.amount, minHeight: 4),
            ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(context.money(d.settled ? d.amount : d.left), style: t.textTheme.titleSmall),
          if (!d.settled && d.paid > 0)
            Text(context.l10n.financeOfAmountShort(context.money(d.amount)), style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// One of the two totals: a label (up to two lines) and what is left in rupiah.
class _Total extends StatelessWidget {
  const _Total({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        children: [
          Text(label, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(context.money(value), style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
