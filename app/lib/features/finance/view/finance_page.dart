import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_expandable_fab/flutter_expandable_fab.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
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
import 'widgets/txn_sheet.dart';

/// Money: a dashboard of the chosen period and the records, filled by Sora, by hand or from receipt photos.
class FinancePage extends StatelessWidget {
  const FinancePage({super.key, this.demo = kDebugMode});

  /// Example records among the account's own (debug builds).
  final bool demo;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => FinanceCubit(ctx.read<FinanceRepository>(), demo: demo)..load(),
    child: const _FinanceView(),
  );
}

class _FinanceView extends StatefulWidget {
  const _FinanceView();

  @override
  State<_FinanceView> createState() => _FinanceViewState();
}

class _FinanceViewState extends State<_FinanceView> {
  late final FinanceCubit _cubit = context.read<FinanceCubit>();
  final _fab = GlobalKey<ExpandableFabState>();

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
    openTxnSheet(context, _cubit, id: id, receipt: context.read<FinanceRepository>().receipt);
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
          appBar: AppBar(
            title: const Text('Keuangan'),
            actions: [
              IconButton(
                tooltip: 'Anggaran',
                onPressed: () => openBudgetSheet(context, _cubit),
                icon: const Icon(TablerIcons.pigMoney),
              ),
              BlocSelector<FinanceCubit, FinanceState, int>(
                selector: (s) => s.filter.active,
                builder: (context, n) => IconButton(
                  tooltip: 'Filter',
                  onPressed: () => openFilterSheet(context, _cubit),
                  icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(TablerIcons.filter)),
                ),
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Ringkasan'),
                Tab(text: 'Transaksi'),
                Tab(text: 'Hutang Piutang'),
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
                tooltip: 'Catat',
                onPressed: onPressed,
                child: const Icon(TablerIcons.plus),
              ),
            ),
            closeButtonBuilder: FloatingActionButtonBuilder(
              size: 56,
              builder: (context, onPressed, progress) => FloatingActionButton(
                heroTag: null, // the open and close buttons are both on screen: one default tag would clash
                tooltip: 'Tutup',
                onPressed: onPressed,
                child: RotationTransition(
                  turns: Tween(begin: -0.125, end: 0.0).animate(progress),
                  child: const Icon(TablerIcons.x),
                ),
              ),
            ),
            children: [
              _FabChoice(label: 'Catat manual', icon: TablerIcons.pencil, onTap: () => _fabDo(() => _edit(null))),
              _FabChoice(
                label: 'Hutang / piutang',
                icon: TablerIcons.cashBanknoteMoveBack,
                onTap: () => _fabDo(() => openDebtSheet(context, _cubit)),
              ),
              _FabChoice(
                label: 'Foto struk',
                icon: TablerIcons.camera,
                onTap: () => _fabDo(() => _photo(ImageSource.camera)),
              ),
              _FabChoice(
                label: 'Struk dari galeri',
                icon: TablerIcons.photo,
                onTap: () => _fabDo(() => _photo(ImageSource.gallery)),
              ),
              _FabChoice(
                label: 'Atur anggaran',
                icon: TablerIcons.pigMoney,
                onTap: () => _fabDo(() => openBudgetSheet(context, _cubit)),
              ),
            ],
          ),
          body: BlocBuilder<FinanceCubit, FinanceState>(
            builder: (context, s) {
              if (s.status == LoadStatus.loading && s.data.txns.isEmpty) return const SizedBox();
              final stats = s.stats(DateTime.now());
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
                          onRefresh: _cubit.load,
                          child: _Summary(
                            stats: stats,
                            state: s,
                            onOpen: _edit,
                            onCat: (c) => _cubit.setFilter(s.filter.copyWith(cats: {c})),
                          ),
                        ),
                        RefreshIndicator(
                          onRefresh: _cubit.load,
                          child: _Records(stats: stats, reading: s.reading.values.toList(), onOpen: _edit),
                        ),
                        RefreshIndicator(
                          onRefresh: _cubit.load,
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
    final active = <String>[
      if (f.type != 'all') f.type == 'in' ? 'Pemasukan' : 'Pengeluaran',
      ...f.cats,
      if (f.need != null) f.need! ? 'Kebutuhan' : 'Keinginan',
      for (final m in f.methods) methods[m] ?? m,
      if (f.merchant.trim().isNotEmpty) '"${f.merchant.trim()}"',
      if (f.minAmount != null || f.maxAmount != null)
        f.minAmount == null
            ? '≤ ${rupiahShort(f.maxAmount!)}'
            : f.maxAmount == null
            ? '≥ ${rupiahShort(f.minAmount!)}'
            : '${rupiahShort(f.minAmount!)}–${rupiahShort(f.maxAmount!)}',
      for (final t in f.tags) '#$t',
      if (f.weekend != null) f.weekend! ? 'Akhir pekan' : 'Hari kerja',
      for (final s in f.sources) const {'sora': 'Sora', 'manual': 'Manual', 'struk': 'Foto struk'}[s] ?? s,
    ];
    return SizedBox(
      height: 52,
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
                      ? '${dayLabel(f.from!)} – ${dayLabel(f.to ?? f.from!)}'
                      : p.label,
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
              label: const Text('Hapus filter'),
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
        children: const [
          EmptyState(
            icon: TablerIcons.wallet,
            title: 'Belum ada catatan keuangan',
            body: 'Bilang ke Sora "tadi beli kopi 18 ribu", catat manual, atau foto struk belanja.',
          ),
        ],
      );
    }
    final rate = s.savingsRate;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Readable(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.5,
                  children: [
                    StatTile(
                      label: 'Pemasukan',
                      value: rupiah(s.income),
                      change: cmp ? FinStats.change(s.income, s.prevIncome) : null,
                    ),
                    StatTile(
                      label: 'Pengeluaran',
                      value: rupiah(s.spending),
                      change: cmp ? FinStats.change(s.spending, s.prevSpending) : null,
                      goodWhenUp: false,
                    ),
                    StatTile(
                      label: 'Saldo bersih',
                      value: rupiah(s.net),
                      change: cmp ? FinStats.change(s.net, s.prevIncome - s.prevSpending) : null,
                      info: 'Pemasukan dikurangi pengeluaran pada periode ini.',
                    ),
                    StatTile(
                      label: 'Rasio tabungan',
                      value: rate == null ? '—' : '${(rate * 100).round()}%',
                      info: 'Bagian pemasukan yang tidak dibelanjakan. Patokan sehat: minimal 20%.',
                    ),
                  ],
                ),
              ),
              if (s.insights.isNotEmpty)
                DashCard(
                  title: 'Insight',
                  info: 'Bocor: pengeluaran kecil yang sering & langganan rutin. Berlebih: lewat anggaran atau di atas 120% rata-rata 3 bulan sebelumnya. Bisa dimaksimalkan: sisa anggaran, rasio tabungan, porsi keinginan.',
                  child: Text(
                    s.insights.map((i) => '${i.title}.').join(' '),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ),
              if (s.shown.isNotEmpty) ...[
                DashCard(
                  title: 'Arus kas',
                  info:
                      'Pemasukan dan pengeluaran per ${const {'day': 'hari', 'week': 'minggu', 'month': 'bulan'}[s.bucketUnit]}. Tekan batang untuk detail.',
                  child: CashflowChart(s),
                ),
                DashCard(
                  title: 'Saldo berjalan',
                  info: 'Akumulasi pemasukan dikurangi pengeluaran sejak awal periode.',
                  child: BalanceLine(s),
                ),
              ],
              if (s.spendingByCat.isNotEmpty)
                DashCard(
                  title: 'Pengeluaran per kategori',
                  info: 'Belanja dari foto struk dipecah per item ke kategorinya masing-masing. Tekan kategori untuk memfilter.',
                  child: CategoryDonut(s.spendingByCat, onTap: onCat),
                ),
              if (s.budgets.isNotEmpty)
                DashCard(
                  title: 'Anggaran',
                  info: 'Terpakai dibanding anggaran bulanan; disesuaikan dengan panjang periode.',
                  child: BudgetBars(s.budgets),
                ),
              if (s.spending > 0) ...[
                DashCard(title: 'Kebutuhan vs keinginan', child: NeedWantBar(s.needWant)),
                DashCard(
                  title: 'Kalender pengeluaran',
                  info: 'Makin gelap, makin besar pengeluaran hari itu. Tekan kotak untuk nominalnya.',
                  child: SpendHeatmap(daily: s.daily, from: from, to: to),
                ),
                DashCard(
                  title: 'Pola hari',
                  info: 'Total pengeluaran per hari dalam seminggu; akhir pekan ditandai lebih pekat.',
                  child: WeekdayBars(s.weekday),
                ),
              ],
              if (s.topMerchants.isNotEmpty)
                DashCard(
                  title: 'Toko teratas',
                  child: MiniTable(
                    header: const ['Toko', 'Transaksi', 'Total'],
                    rows: [
                      for (final m in s.topMerchants)
                        [Text(m.name, overflow: TextOverflow.ellipsis), Text('${m.count}×'), Text(rupiah(m.total))],
                    ],
                  ),
                ),
              if (s.biggest.isNotEmpty)
                DashCard(
                  title: 'Pengeluaran terbesar',
                  child: MiniTable(
                    header: const ['Transaksi', 'Tanggal', 'Nominal'],
                    rows: [
                      for (final t in s.biggest) [_CatLabel(t), Text(dayLabel(t.day)), Text(rupiah(t.amount))],
                    ],
                    onTap: (i) {
                      final id = _idOf(s.biggest[i]);
                      if (id != null) onOpen(id);
                    },
                  ),
                ),
              if (s.recurring.isNotEmpty)
                DashCard(
                  title: 'Tagihan & langganan rutin',
                  info: 'Toko yang ditagih di 2 bulan berbeda atau lebih dengan nominal yang mirip (±10%), dari semua catatan.',
                  child: MiniTable(
                    header: const ['Toko', 'Bulan', 'Per bulan'],
                    rows: [
                      for (final r in s.recurring)
                        [
                          Text(r.merchant, overflow: TextOverflow.ellipsis),
                          Text('${r.months}'),
                          Text(rupiah(r.amount)),
                        ],
                    ],
                  ),
                ),
              if (s.shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Tidak ada transaksi di periode & filter ini.', textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CatLabel extends StatelessWidget {
  const _CatLabel(this.t);
  final Txn t;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(catIcon(t.cat), size: 16, color: catColor(t.cat)),
      const SizedBox(width: 8),
      Expanded(child: Text(txnTitle(t), overflow: TextOverflow.ellipsis)),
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
    final rows = <Widget>[
      for (final _ in reading)
        ListTile(
          leading: CircleAvatar(
            backgroundColor: t.colorScheme.surfaceContainerHighest,
            child: const Icon(TablerIcons.receipt, size: 20),
          ),
          title: const Shimmer(child: Text('Membaca struk…')),
        ),
    ];
    final spentOn = <String, int>{};
    for (final y in stats.shown) {
      if (!y.income) spentOn.update(y.at.substring(0, 10), (v) => v + y.amount, ifAbsent: () => y.amount);
    }
    String? day;
    for (final x in stats.shown) {
      if (x.at.substring(0, 10) != day) {
        day = x.at.substring(0, 10);
        final total = spentOn[day] ?? 0;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              children: [
                Text(dayLabel(x.day), style: t.textTheme.labelLarge),
                const Spacer(),
                if (total > 0)
                  Text(
                    '-${rupiah(total)}',
                    style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        );
      }
      final id = ids[x];
      rows.add(
        ListTile(
          onTap: id == null ? null : () => onOpen(id),
          leading: CircleAvatar(
            backgroundColor: catColor(x.cat).withValues(alpha: 0.16),
            child: Icon(catIcon(x.cat), size: 20, color: catColor(x.cat)),
          ),
          title: Text(txnTitle(x), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              x.cat,
              if (x.method != null) methods[x.method] ?? x.method!,
              if (x.amount == 0) 'perlu dilengkapi',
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
                '${x.income ? '+' : '-'}${rupiah(x.amount)}',
                style: t.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: x.income ? incomeColor(t.brightness) : null,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return ListView(
        children: const [
          EmptyState(
            icon: TablerIcons.receipt,
            title: 'Tidak ada transaksi',
            body: 'Ubah periode atau filter, atau catat yang baru.',
          ),
        ],
      );
    }
    // Lazy: an eager Column of every row took 330 ms to build and 450 ms to lay out at 100 records.
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: rows.length,
      itemBuilder: (_, i) => Readable(child: rows[i]),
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
