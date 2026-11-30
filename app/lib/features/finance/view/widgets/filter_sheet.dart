// The filter sheet (everything but the period, which sits on the page) and the monthly budget sheet.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/keyboard_inset.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/categories.dart';
import '../../data/fin_filter.dart';
import '../../data/fin_stats.dart';

Future<void> openFilterSheet(BuildContext context, FinanceCubit cubit) {
  final sheet = _FilterSheet(cubit); // one instance, as in openBudgetSheet
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => sheet,
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet(this.cubit);
  final FinanceCubit cubit;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late FinFilter _f = widget.cubit.state.filter;
  late final _merchant = TextEditingController(text: _f.merchant);
  late final _min = TextEditingController(text: _f.minAmount?.toString() ?? '');
  late final _max = TextEditingController(text: _f.maxAmount?.toString() ?? '');

  /// Every change applies at once: the dashboard behind the sheet follows.
  void _set(FinFilter f) {
    setState(() => _f = f);
    widget.cubit.setFilter(f);
  }

  @override
  void dispose() {
    _merchant.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Set<String> _toggle(Set<String> s, String v) => s.contains(v) ? ({...s}..remove(v)) : {...s, v};

  Widget _title(String s) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(s, style: Theme.of(context).textTheme.labelLarge),
  );

  @override
  Widget build(BuildContext context) {
    final cats = [
      ...{if (_f.type != 'in') ...outCats, if (_f.type != 'out') ...inCats},
    ];
    final tags = widget.cubit.state.tags.toList()..sort();
    return KeyboardInset(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Filter', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: _f.active == 0
                      ? null
                      : () {
                          _merchant.clear();
                          _min.clear();
                          _max.clear();
                          _set(_f.cleared());
                        },
                  child: const Text('Reset'),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bandingkan dengan periode sebelumnya'),
              value: _f.compare,
              onChanged: (v) => _set(_f.copyWith(compare: v)),
            ),
            _title('Jenis'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('Semua')),
                ButtonSegment(value: 'out', label: Text('Pengeluaran')),
                ButtonSegment(value: 'in', label: Text('Pemasukan')),
              ],
              selected: {_f.type},
              onSelectionChanged: (s) => _set(_f.copyWith(type: s.first)),
            ),
            _title('Kategori'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in cats)
                  FilterChip(
                    avatar: Icon(catIcon(c), size: 16, color: catColor(c)),
                    label: Text(c),
                    selected: _f.cats.contains(c),
                    onSelected: (_) => _set(_f.copyWith(cats: _toggle(_f.cats, c))),
                  ),
              ],
            ),
            _title('Kebutuhan / keinginan'),
            SegmentedButton<bool?>(
              emptySelectionAllowed: true,
              segments: const [
                ButtonSegment(value: true, label: Text('Kebutuhan')),
                ButtonSegment(value: false, label: Text('Keinginan')),
              ],
              selected: {?_f.need},
              onSelectionChanged: (s) => _set(_f.copyWith(need: () => s.firstOrNull)),
            ),
            _title('Metode pembayaran'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in methods.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: _f.methods.contains(e.key),
                    onSelected: (_) => _set(_f.copyWith(methods: _toggle(_f.methods, e.key))),
                  ),
              ],
            ),
            _title('Toko / keterangan'),
            TextField(
              controller: _merchant,
              decoration: const InputDecoration(hintText: 'mis. Indomaret'),
              onChanged: (v) => _set(_f.copyWith(merchant: v)),
            ),
            _title('Nominal'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _min,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Minimal', prefixText: 'Rp '),
                    onChanged: (v) => _set(_f.copyWith(minAmount: () => int.tryParse(v))),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Maksimal', prefixText: 'Rp '),
                    onChanged: (v) => _set(_f.copyWith(maxAmount: () => int.tryParse(v))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ActionChip(
              label: Text('Hanya transaksi kecil (< ${rupiah(smallSpend)})'),
              onPressed: () {
                _min.clear();
                _max.text = '${smallSpend - 1}';
                _set(_f.copyWith(minAmount: () => null, maxAmount: () => smallSpend - 1, type: 'out'));
              },
            ),
            if (tags.isNotEmpty) ...[
              _title('Tag'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in tags)
                    FilterChip(
                      label: Text('#$t'),
                      selected: _f.tags.contains(t),
                      onSelected: (_) => _set(_f.copyWith(tags: _toggle(_f.tags, t))),
                    ),
                ],
              ),
            ],
            _title('Hari'),
            SegmentedButton<bool?>(
              emptySelectionAllowed: true,
              segments: const [
                ButtonSegment(value: false, label: Text('Hari kerja')),
                ButtonSegment(value: true, label: Text('Akhir pekan')),
              ],
              selected: {?_f.weekend},
              onSelectionChanged: (s) => _set(_f.copyWith(weekend: () => s.firstOrNull)),
            ),
            _title('Dicatat lewat'),
            Wrap(
              spacing: 8,
              children: [
                for (final (k, l) in const [('sora', 'Sora'), ('manual', 'Manual'), ('struk', 'Foto struk')])
                  FilterChip(
                    label: Text(l),
                    selected: _f.sources.contains(k),
                    onSelected: (_) => _set(_f.copyWith(sources: _toggle(_f.sources, k))),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> openBudgetSheet(BuildContext context, FinanceCubit cubit) {
  // One instance: the sheet's route calls `builder` again on every keyboard frame, and a new widget rebuilt all fields.
  final sheet = _BudgetSheet(cubit);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => sheet,
  );
}

class _BudgetSheet extends StatelessWidget {
  const _BudgetSheet(this.cubit);
  final FinanceCubit cubit;

  @override
  Widget build(BuildContext context) {
    final budgets = cubit.state.data.budgets;
    return KeyboardInset(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              Text('Anggaran bulanan', style: Theme.of(context).textTheme.titleMedium),
              const Tooltip(
                message: 'Batas pengeluaran per bulan untuk tiap kategori. Untuk periode selain bulanan, anggaran disesuaikan dengan jumlah harinya.',
                triggerMode: TooltipTriggerMode.tap,
                child: Padding(padding: EdgeInsets.all(6), child: Icon(Icons.info_outline, size: 16)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final c in outCats.where((c) => c != 'Tabungan & Investasi'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(catIcon(c), size: 18, color: catColor(c)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(c)),
                  SizedBox(
                    width: 140,
                    child: TextFormField(
                      initialValue: budgets[c]?.toString() ?? '',
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.right,
                      decoration: const InputDecoration(prefixText: 'Rp ', hintText: '—', isDense: true),
                      onFieldSubmitted: (v) => cubit.setBudget(c, int.tryParse(v) ?? 0),
                      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                      onChanged: (v) => _debounced(c, v),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Saves a typed budget once typing pauses (no save button to forget).
  void _debounced(String cat, String v) {
    _timers[cat]?.cancel();
    _timers[cat] = Timer(const Duration(milliseconds: 700), () => cubit.setBudget(cat, int.tryParse(v) ?? 0));
  }

  static final _timers = <String, Timer>{};
}
