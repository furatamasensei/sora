// The overview's Hutang Piutang section: what others owe the owner and what the owner owes, then each open debt
// (late ones first); the settled ones wait behind a button. Tapping a debt opens it (payments, settle, edit, delete).
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/debt.dart';
import 'charts.dart' show DashCard, dayLabel;
import 'debt_sheet.dart';
import 'money.dart';

class DebtsSection extends StatefulWidget {
  const DebtsSection({super.key, required this.cubit, required this.debts, required this.today});
  final FinanceCubit cubit;
  final Map<String, Debt> debts;

  /// YYYY-MM-DD, for late debts.
  final String today;

  @override
  State<DebtsSection> createState() => _DebtsSectionState();
}

class _DebtsSectionState extends State<DebtsSection> {
  bool _settledOpen = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    if (w.debts.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    final open = w.debts.entries.where((e) => !e.value.settled).toList()
      ..sort((a, b) {
        final late = (b.value.late(w.today) ? 1 : 0) - (a.value.late(w.today) ? 1 : 0);
        if (late != 0) return late;
        return (a.value.due ?? '9999').compareTo(b.value.due ?? '9999');
      });
    final settled = w.debts.entries.where((e) => e.value.settled).toList()
      ..sort((a, b) => b.value.updated.compareTo(a.value.updated));
    int total(String dir) => open.where((e) => e.value.dir == dir).fold(0, (s, e) => s + e.value.left);
    // the two totals read like the income and spending lines at the top of the overview
    Widget line(IconData icon, String label, int v) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
          MoneyText(v, style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
    return DashCard(
      title: context.l10n.financeTabDebts,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(TablerIcons.arrowDownLeft, context.l10n.financeDebtsTotalOwed, total('piutang')),
          line(TablerIcons.arrowUpRight, context.l10n.financeDebtsTotalOwe, total('hutang')),
          for (final e in open) _DebtRow(id: e.key, d: e.value, today: w.today, cubit: w.cubit),
          if (_settledOpen)
            for (final e in settled) _DebtRow(id: e.key, d: e.value, today: w.today, cubit: w.cubit),
          if (settled.isNotEmpty)
            TextButton.icon(
              onPressed: () => setState(() => _settledOpen = !_settledOpen),
              icon: Icon(_settledOpen ? TablerIcons.chevronUp : TablerIcons.chevronDown, size: 18),
              label: Text('${context.l10n.financeDebtsSettledTitle} (${settled.length})'),
            ),
        ],
      ),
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
        late
            ? context.l10n.financeLate(dayLabel(context, due))
            : context.l10n.financeDueDateNote(dayLabel(context, due)),
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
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
            Text(
              context.l10n.financeOfAmountShort(context.money(d.amount)),
              style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
