// The top of the Finance overview: the period's net, large and on the page, then income and spending as two
// plain lines with their change against the period before.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/categories.dart' show incomeColor;
import '../../data/fin_stats.dart';
import 'money.dart';

String _pct(double? r) => r == null ? '—' : '${(r * 100).round()}%';

/// The change against the period before, coloured by whether it is good news.
class _Change extends StatelessWidget {
  const _Change(this.c, {this.goodWhenUp = true});
  final double? c;
  final bool goodWhenUp;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = this.c;
    if (c == null || c == 0) return const SizedBox.shrink();
    final tone = (c > 0) == goodWhenUp ? incomeColor(t.brightness) : t.colorScheme.error;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(c > 0 ? TablerIcons.arrowUpRight : TablerIcons.arrowDownRight, size: 14, color: tone),
        Text('${(c.abs() * 100).round()}%', style: t.textTheme.labelSmall?.copyWith(color: tone)),
      ],
    );
  }
}

class BalanceHead extends StatelessWidget {
  const BalanceHead({super.key, required this.s, required this.cmp});
  final FinStats s;
  final bool cmp;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    Widget line(IconData icon, Color c, String label, num v, double? change, bool goodWhenUp) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
          if (cmp) Padding(padding: const EdgeInsets.only(right: 8), child: _Change(change, goodWhenUp: goodWhenUp)),
          // a narrow phone at a large text size: the amount shrinks rather than overflow
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: MoneyText(v, style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(l.financeNet, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${_pct(s.savingsRate)} ${l.financeSavingsRate.toLowerCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          MoneyText(s.net, style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1)),
          const SizedBox(height: 6),
          line(TablerIcons.arrowDownLeft, incomeColor(t.brightness), l.financeIncome, s.income,
              FinStats.change(s.income, s.prevIncome), true),
          line(TablerIcons.arrowUpRight, t.colorScheme.onSurfaceVariant, l.financeSpending, s.spending,
              FinStats.change(s.spending, s.prevSpending), false),
        ],
      ),
    );
  }
}
