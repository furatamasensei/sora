import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_expandable_fab/flutter_expandable_fab.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
import '../../../l10n/l10n.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/readable.dart';
import '../../../core/widgets/shimmer.dart';
import '../bloc/finance_cubit.dart';
import '../data/categories.dart';
import '../data/fin_filter.dart';
import '../data/fin_stats.dart';
import '../data/finance_repository.dart';
import '../data/txn.dart';
import 'widgets/charts.dart';
import 'widgets/filter_sheet.dart';
import 'widgets/debt_sheet.dart';
import 'widgets/debts_tab.dart';
import 'widgets/money.dart';
import 'widgets/txn_detail_sheet.dart';
import 'widgets/txn_sheet.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// Money: a dashboard of the chosen period and the records, filled by Sora, by hand or from receipt photos.
class FinancePage extends StatelessWidget {
  const FinancePage({super.key, this.demo = false});

  /// Example records among the account's own (debug builds).
  final bool demo;

  @override
  Widget build(BuildContext context) {
    // Read here: a provider's create runs inside a child's initState, where an inherited lookup that listens throws.
    final l10n = context.l10n;
    return BlocProvider(
      create: (ctx) =>
          FinanceCubit(ctx.read<FinanceRepository>(), demo: demo, l10n: l10n, money: context.money)..load(),
      child: const _FinanceView(),
    );
  }
}

class _FinanceView extends StatefulWidget {
  const _FinanceView();

  @override
  State<_FinanceView> createState() => _FinanceViewState();
}

class _FinanceViewState extends State<_FinanceView> {
  late final FinanceCubit _cubit = context.read<FinanceCubit>();
  final _fab = GlobalKey<ExpandableFabState>();
  FinData? _statsData;
  FinFilter? _statsFilter;
  int? _statsDay;
  Locale? _statsLocale;
  FinStats? _statsCache;

  FinStats _statsFor(BuildContext context, FinanceState s) {
    final now = DateTime.now();
    final dayKey = now.year * 10000 + now.month * 100 + now.day;
    final locale = Localizations.localeOf(context);
    if (_statsCache != null &&
        identical(_statsData, s.data) &&
        _statsFilter == s.filter &&
        _statsDay == dayKey &&
        _statsLocale == locale) {
      return _statsCache!;
    }
    _statsData = s.data;
    _statsFilter = s.filter;
    _statsDay = dayKey;
    _statsLocale = locale;
    return _statsCache = s.stats(now, l10n: context.l10n, money: context.money);
  }

  void _fabDo(VoidCallback act) {
    _fab.currentState?.toggle();
    act();
  }

  void _edit(String? id) {
    // a loan's money record opens its debt (it changes with it, never on its own)
    final link = id == null ? null : _cubit.state.data.txns[id]?.debt;
    if (link != null) {
      openDebtDetail(context, _cubit, link.split('/').first);
      return;
    }
    final receipt = context.read<FinanceRepository>().receipt;
    if (id == null) {
      openTxnSheet(context, _cubit, receipt: receipt);
    } else {
      openTxnDetail(context, _cubit, id: id, receipt: receipt);
    }
  }

  Future<void> _photo(ImageSource source) async {
    final x = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 85);
    if (x == null) return;
    final ext = x.name.split('.').last.toLowerCase();
    await _cubit.addReceipt(await x.readAsBytes(), ext == 'png' ? 'image/png' : 'image/jpeg');
  }

  Future<void> _period(Period p) async {
    if (p != Period.custom) return _cubit.setFilter(_cubit.state.filter.copyWith(period: p));
    final now = DateTime.now();
    final f = _cubit.state.filter;
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: f.from == null ? null : DateTimeRange(start: f.from!, end: f.to ?? now),
    );
    if (r != null) _cubit.setFilter(f.copyWith(period: Period.custom, from: r.start, to: r.end));
  }

  @override
  Widget build(BuildContext context) => BlocListener<FinanceCubit, FinanceState>(
    listenWhen: (a, b) => b.messageId != a.messageId && b.message != null,
    // the newest replaces the one showing ("Membaca struk…" → "Tersimpan: …"), never queued behind it
    listener: (context, s) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s.message!))),
    child: DefaultTabController(
      length: 3,
      // no field of its own (its sheets keep above the keyboard)
      child: IgnoreKeyboard(
        child: Scaffold(
          appBar: FadeAppBar(
            title: Text(context.l10n.financeTitle),
            actions: [
              BlocSelector<FinanceCubit, FinanceState, int>(
                selector: (s) => s.filter.active,
                builder: (context, n) => IconButton(
                  tooltip: context.l10n.financeFilter,
                  onPressed: () => openFilterSheet(context, _cubit),
                  icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(TablerIcons.filter)),
                ),
              ),
            ],
            bottom: TabBar(
              tabs: [
                Tab(text: context.l10n.financeTabSummary),
                Tab(text: context.l10n.financeTabRecords),
                Tab(text: context.l10n.financeTabDebts),
              ],
            ),
          ),
          floatingActionButtonLocation: ExpandableFab.location,
          floatingActionButton: ExpandableFab(
            key: _fab,
            type: ExpandableFabType.up,
            distance: 64,
            childrenAnimation: ExpandableFabAnimation.none,
            overlayStyle: ExpandableFabOverlayStyle(color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.32)),
            openButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, _) => FloatingActionButton(
                heroTag: null,
                tooltip: context.l10n.financeAdd,
                onPressed: onPressed,
                child: const Icon(TablerIcons.plus),
              ),
            ),
            closeButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, progress) => FloatingActionButton(
                heroTag: null, // the open and close buttons are both on screen: one default tag would clash
                tooltip: context.l10n.financeClose,
                onPressed: onPressed,
                child: RotationTransition(
                  turns: Tween(begin: -0.125, end: 0.0).animate(progress),
                  child: const Icon(TablerIcons.x),
                ),
              ),
            ),
            children: [
              _FabChoice(
                label: context.l10n.financeAddManual,
                icon: TablerIcons.pencil,
                onTap: () => _fabDo(() => _edit(null)),
              ),
              _FabChoice(
                label: context.l10n.financeAddDebt,
                icon: TablerIcons.cashBanknoteMoveBack,
                onTap: () => _fabDo(() => openDebtSheet(context, _cubit)),
              ),
              _FabChoice(
                label: context.l10n.financePhotoReceipt,
                icon: TablerIcons.camera,
                onTap: () => _fabDo(() => _photo(ImageSource.camera)),
              ),
              _FabChoice(
                label: context.l10n.financeReceiptGallery,
                icon: TablerIcons.photo,
                onTap: () => _fabDo(() => _photo(ImageSource.gallery)),
              ),
              _FabChoice(
                label: context.l10n.financeSetBudget,
                icon: TablerIcons.pigMoney,
                onTap: () => _fabDo(() => openBudgetSheet(context, _cubit)),
              ),
            ],
          ),
          body: BlocBuilder<FinanceCubit, FinanceState>(
            builder: (context, s) {
              if (s.status == LoadStatus.loading && s.data.txns.isEmpty) return const SizedBox();
              final stats = _statsFor(context, s);
              final summary = _Summary(
                stats: stats,
                state: s,
                onOpen: _edit,
                onCat: (c) => _cubit.setFilter(s.filter.copyWith(cats: {c})),
              );
              return Column(
                children: [
                  // the period and filters shape the first two tabs only; debts are shown whole
                  Builder(
                    builder: (context) {
                      final tabs = DefaultTabController.of(context);
                      return ListenableBuilder(
                        listenable: tabs,
                        builder: (context, _) => tabs.index == 2
                            ? const SizedBox.shrink()
                            : _PeriodBar(
                                filter: s.filter,
                                onPick: _period,
                                onClear: () => _cubit.setFilter(s.filter.cleared()),
                                onOpen: () => openFilterSheet(context, _cubit),
                              ),
                      );
                    },
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        RefreshIndicator(
                          onRefresh: () => _cubit.load(force: true),
                          child: WindowSize.of(context) == WindowSize.expanded
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 3, child: summary),
                                    const VerticalDivider(width: 1),
                                    Expanded(
                                      flex: 2,
                                      child: _Records(stats: stats, reading: s.reading.values.toList(), onOpen: _edit),
                                    ),
                                  ],
                                )
                              : summary,
                        ),
                        RefreshIndicator(
                          onRefresh: () => _cubit.load(force: true),
                          child: _Records(stats: stats, reading: s.reading.values.toList(), onOpen: _edit),
                        ),
                        RefreshIndicator(
                          onRefresh: () => _cubit.load(force: true),
                          child: DebtsTab(cubit: _cubit, debts: s.data.debts, today: _cubit.today),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// The period chips (always visible) and a chip per active filter.
class _PeriodBar extends StatelessWidget {
  const _PeriodBar({required this.filter, required this.onPick, required this.onClear, required this.onOpen});
  final FinFilter filter;
  final void Function(Period) onPick;
  final VoidCallback onClear, onOpen;

  @override
  Widget build(BuildContext context) {
    final f = filter;
    final l10n = context.l10n;
    final active = <String>[
      if (f.type != 'all') f.type == 'in' ? l10n.financeIncome : l10n.financeSpending,
      ...f.cats.map((c) => catLabel(context, c)),
      if (f.need != null) f.need! ? l10n.financeNeed : l10n.financeWant,
      for (final m in f.methods) methodLabel(context, m),
      if (f.merchant.trim().isNotEmpty) '"${f.merchant.trim()}"',
      if (f.minAmount != null || f.maxAmount != null)
        f.minAmount == null
            ? '≤ ${context.moneyShort(f.maxAmount!)}'
            : f.maxAmount == null
            ? '≥ ${context.moneyShort(f.minAmount!)}'
            : '${context.moneyShort(f.minAmount!)}–${context.moneyShort(f.maxAmount!)}',
      for (final t in f.tags) '#$t',
      if (f.weekend != null) f.weekend! ? l10n.financeWeekend : l10n.financeWeekday,
      for (final s in f.sources)
        switch (s) {
          'sora' => 'Sora',
          'manual' => l10n.financeSourceManual,
          'struk' => l10n.financePhotoReceipt,
          _ => s,
        },
    ];
    return SizedBox(
      // pills grow with the text size, so they are never squeezed
      height: MediaQuery.textScalerOf(context).scale(24) + 28,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          for (final p in Period.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(
                  p == Period.custom && f.period == Period.custom && f.from != null
                      ? '${dayLabel(context, f.from!)} – ${dayLabel(context, f.to ?? f.from!)}'
                      : _periodLabel(context, p),
                ),
                selected: f.period == p,
                onSelected: (_) => onPick(p),
              ),
            ),
          if (active.isNotEmpty) ...[
            const VerticalDivider(width: 16),
            for (final a in active)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(label: Text(a), onPressed: onOpen),
              ),
            ActionChip(
              avatar: const Icon(TablerIcons.x, size: 16),
              label: Text(context.l10n.financeClearFilter),
              onPressed: onClear,
            ),
          ],
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.stats, required this.state, required this.onOpen, required this.onCat});
  final FinStats stats;
  final FinanceState state;
  final void Function(String id) onOpen;
  final void Function(String cat) onCat;

  String? _idOf(Txn t) => state.data.txns.entries.where((e) => identical(e.value, t)).firstOrNull?.key;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final cmp = state.filter.compare;
    final (from, to) = state.filter.range(s.now);
    if (state.data.txns.isEmpty && state.reading.isEmpty) {
      return ListView(
        children: [
          EmptyState(
            icon: TablerIcons.wallet,
            title: context.l10n.financeEmptyTitle,
            body: context.l10n.financeEmptyBody,
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Readable(
          child: Column(
            children: [
              _Hero(stats: s, compare: cmp),
              if (s.insights.isNotEmpty)
                DashCard(
                  title: context.l10n.financeInsight,
                  info: context.l10n.financeInsightInfo,
                  child: Text(
                    s.insights.map((i) => '${i.title}.').join(' '),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ),
              if (s.shown.isNotEmpty)
                DashCard(
                  title: context.l10n.financeCashflow,
                  info: context.l10n.financeCashflowInfo(switch (s.bucketUnit) {
                    'day' => context.l10n.financeUnitDay,
                    'week' => context.l10n.financeUnitWeek,
                    _ => context.l10n.financeUnitMonth,
                  }),
                  child: CashflowChart(s),
                ),
              if (s.spendingByCat.isNotEmpty)
                DashCard(
                  title: context.l10n.financeSpendingByCat,
                  info: context.l10n.financeSpendingByCatInfo,
                  child: CategoryDonut(s.spendingByCat, onTap: onCat),
                ),
              if (s.budgets.isNotEmpty)
                DashCard(
                  title: context.l10n.financeBudget,
                  info: context.l10n.financeBudgetInfo,
                  child: BudgetBars(s.budgets),
                ),
              // the everyday picture above; the rest waits behind one button so the page reads at a glance
              _MoreDetails(
                children: [
                  if (s.shown.isNotEmpty)
                    DashCard(
                      title: context.l10n.financeBalance,
                      info: context.l10n.financeBalanceInfo,
                      child: BalanceLine(s),
                    ),
                  if (s.spending > 0) ...[
                    DashCard(title: context.l10n.financeNeedWant, child: NeedWantBar(s.needWant)),
                    DashCard(
                      title: context.l10n.financeSpendCalendar,
                      info: context.l10n.financeSpendCalendarInfo,
                      child: SpendHeatmap(daily: s.daily, from: from, to: to),
                    ),
                    DashCard(
                      title: context.l10n.financeDayPattern,
                      info: context.l10n.financeDayPatternInfo,
                      child: WeekdayBars(s.weekday),
                    ),
                  ],
                  if (s.topMerchants.isNotEmpty)
                    DashCard(
                      title: context.l10n.financeTopMerchants,
                      child: MiniTable(
                        header: [
                          context.l10n.financeHeaderShop,
                          context.l10n.financeHeaderTransactions,
                          context.l10n.financeHeaderTotal,
                        ],
                        rows: [
                          for (final m in s.topMerchants)
                            [Text(m.name, overflow: TextOverflow.ellipsis), Text('${m.count}×'), MoneyText(m.total)],
                        ],
                      ),
                    ),
                  if (s.biggest.isNotEmpty)
                    DashCard(
                      title: context.l10n.financeBiggest,
                      child: MiniTable(
                        header: [
                          context.l10n.financeHeaderTransactions,
                          context.l10n.financeHeaderDate,
                          context.l10n.financeHeaderAmount,
                        ],
                        rows: [
                          for (final t in s.biggest)
                            [_CatLabel(t, label: txnTitle(t)), Text(dayLabel(context, t.day)), MoneyText(t.amount)],
                        ],
                        onTap: (i) {
                          final id = _idOf(s.biggest[i]);
                          if (id != null) onOpen(id);
                        },
                      ),
                    ),
                  if (s.recurring.isNotEmpty)
                    DashCard(
                      title: context.l10n.financeRecurring,
                      info: context.l10n.financeRecurringInfo,
                      child: MiniTable(
                        header: [
                          context.l10n.financeHeaderShop,
                          context.l10n.financeHeaderMonth,
                          context.l10n.financeHeaderPerMonth,
                        ],
                        rows: [
                          for (final r in s.recurring)
                            [
                              Text(r.merchant, overflow: TextOverflow.ellipsis),
                              Text('${r.months}'),
                              MoneyText(r.amount),
                            ],
                        ],
                      ),
                    ),
                ],
              ),
              if (s.shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(context.l10n.financeNoTxnsInPeriod, textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The period at a glance: what is left large, money in and out beside each other, and how much of the income stayed.
class _Hero extends StatelessWidget {
  const _Hero({required this.stats, required this.compare});
  final FinStats stats;
  final bool compare;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final s = stats;
    final on = scheme.onPrimaryContainer;
    final rate = s.savingsRate;
    final change = compare ? FinStats.change(s.net, s.prevIncome - s.prevSpending) : null;

    Widget flow(IconData icon, Color tint, String label, int amount) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: scheme.surface.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(18)),
        child: Row(
          spacing: 10,
          children: [
            CircleAvatar(radius: 16, backgroundColor: tint.withValues(alpha: 0.18), child: Icon(icon, size: 18, color: tint)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: t.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  MoneyText(amount, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.financeNet, style: t.textTheme.titleSmall?.copyWith(color: on))),
              if (change != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: scheme.surface.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    '${change >= 0 ? '+' : ''}${(change * 100).round()}%',
                    style: t.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${s.net < 0 ? '-' : ''}${context.money(s.net.abs())}',
            maxLines: 1,
            style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800, color: on),
          ),
          const SizedBox(height: 16),
          Row(
            spacing: 10,
            children: [
              flow(TablerIcons.arrowDownLeft, incomeColor(t.brightness), l10n.financeIncome, s.income),
              flow(TablerIcons.arrowUpRight, scheme.error, l10n.financeSpending, s.spending),
            ],
          ),
          if (rate != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Text(l10n.financeSavingsRate, style: t.textTheme.labelLarge?.copyWith(color: on))),
                Text('${(rate * 100).round()}%', style: t.textTheme.labelLarge?.copyWith(color: on, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: rate.clamp(0.0, 1.0),
                minHeight: 10,
                color: on,
                backgroundColor: scheme.surface.withValues(alpha: 0.45),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The less-used charts and tables, closed until asked for.
class _MoreDetails extends StatefulWidget {
  const _MoreDetails({required this.children});
  final List<Widget> children;

  @override
  State<_MoreDetails> createState() => _MoreDetailsState();
}

class _MoreDetailsState extends State<_MoreDetails> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: Column(
        children: [
          if (_open) ...widget.children,
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(_open ? TablerIcons.chevronUp : TablerIcons.chevronDown, size: 18),
              label: Text(_open ? context.l10n.financeFewerDetails : context.l10n.financeMoreDetails),
            ),
          ),
        ],
      ),
    );
  }
}

class _CatLabel extends StatelessWidget {
  const _CatLabel(this.t, {required this.label});
  final Txn t;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(catIcon(t.cat), size: 16, color: catColor(t.cat)),
      const SizedBox(width: 8),
      Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
    ],
  );
}

/// The records of the period, grouped by day, receipts still being read on top.
class _Records extends StatelessWidget {
  const _Records({required this.stats, required this.reading, required this.onOpen});
  final FinStats stats;
  final List<Txn> reading;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final state = context.read<FinanceCubit>().state;
    final ids = {for (final e in state.data.txns.entries) e.value: e.key};
    final spentOn = <String, int>{};
    for (final y in stats.shown) {
      if (!y.income) spentOn.update(y.at.substring(0, 10), (v) => v + y.amount, ifAbsent: () => y.amount);
    }
    // the day headers are worked out up front (they are cheap); each record's row builds as it scrolls in
    final plan = <({String? day, int total, Txn? txn})>[];
    String? day;
    for (final x in stats.shown) {
      final on = x.at.substring(0, 10);
      if (on != day) {
        day = on;
        plan.add((day: day, total: spentOn[day] ?? 0, txn: null));
      }
      plan.add((day: null, total: 0, txn: x));
    }
    if (reading.isEmpty && plan.isEmpty) {
      return ListView(
        children: [
          EmptyState(
            icon: TablerIcons.receipt,
            title: context.l10n.financeNoTxnsTitle,
            body: context.l10n.financeNoTxnsBody,
          ),
        ],
      );
    }
    // Lazy: an eager Column of every row took 330 ms to build and 450 ms to lay out at 100 records.
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: reading.length + plan.length,
      itemBuilder: (_, i) {
        if (i < reading.length) {
          return Readable(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: t.colorScheme.surfaceContainerHighest,
                child: const Icon(TablerIcons.receipt, size: 20),
              ),
              title: Shimmer(child: Text(context.l10n.financeReadingReceipt)),
            ),
          );
        }
        final row = plan[i - reading.length];
        if (row.txn == null) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 16, 6),
            child: Row(
              children: [
                Text(
                  dayLabel(context, DateTime.parse(row.day!)),
                  style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (row.total > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '-${context.money(row.total)}',
                      style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          );
        }
        final x = row.txn!;
        final id = ids[x];
        return Readable(
          child: ListTile(
            onTap: id == null ? null : () => onOpen(id),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: catColor(x.cat).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(catIcon(x.cat), size: 22, color: catColor(x.cat)),
            ),
            title: Text(
              txnTitle(x),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                catLabel(context, x.cat),
                if (x.method != null) methodLabel(context, x.method!),
                if (x.amount == 0) context.l10n.financeIncomplete,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (x.src == 'sora')
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(TablerIcons.microphone, size: 14, color: t.colorScheme.onSurfaceVariant),
                  ),
                if (x.src == 'struk')
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(TablerIcons.receipt, size: 14, color: t.colorScheme.onSurfaceVariant),
                  ),
                Text(
                  '${x.income ? '+' : '-'}${context.money(x.amount)}',
                  style: t.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: x.income ? incomeColor(t.brightness) : null,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FabChoice extends StatelessWidget {
  const _FabChoice({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: scheme.surfaceContainerHigh,
          elevation: 2,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
        ),
        const SizedBox(width: 12),
        FloatingActionButton.small(heroTag: null, onPressed: onTap, child: Icon(icon)),
      ],
    );
  }
}

/// A period's chip, in the user's language.
String _periodLabel(BuildContext context, Period p) => switch (p) {
  Period.today => context.l10n.financePeriodToday,
  Period.week => context.l10n.financePeriodWeek,
  Period.month => context.l10n.financePeriodMonth,
  Period.lastMonth => context.l10n.financePeriodLastMonth,
  Period.threeMonths => context.l10n.financePeriodThreeMonths,
  Period.year => context.l10n.financePeriodYear,
  Period.custom => context.l10n.financePeriodCustom,
};
