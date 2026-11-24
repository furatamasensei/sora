import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/finance/data/demo_data.dart';
import 'package:yui_companion/features/finance/data/fin_filter.dart';
import 'package:yui_companion/features/finance/data/fin_stats.dart';

void main() {
  test('demo data fills every part of the dashboard', () {
    final now = DateTime(2026, 11, 24);
    final d = demoFinance(now);
    final s = FinStats.of(d.txns.values, const FinFilter(), now, budgets: d.budgets);
    expect(d.txns.values.map((t) => t.day.month).toSet().length, greaterThanOrEqualTo(4));
    expect(d.txns.values.any((t) => t.day.isAfter(now)), false, reason: 'nothing in the future');
    expect(s.income, greaterThan(s.spending));
    expect(s.recurring.map((r) => r.merchant), containsAll(['Netflix', 'Spotify']));
    expect({for (final i in s.insights) i.kind}, InsightKind.values.toSet());
    expect(s.topMerchants.length, 5);
    expect(d.txns.values.any((t) => t.items.isNotEmpty && t.src == 'struk'), true);
    expect({for (final t in d.txns.values) t.src}, {'sora', 'manual', 'struk'});
  });
}
