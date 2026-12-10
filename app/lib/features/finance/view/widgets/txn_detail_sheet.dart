// A record, read only: the amount large, what it was for, and when. Editing opens the form; the detail never is one.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/finance_cubit.dart';
import '../../data/categories.dart';
import '../../data/fin_stats.dart' show txnTitle;
import '../../data/txn.dart';
import 'charts.dart' show dayLabel;
import 'money.dart';
import 'txn_sheet.dart';

Future<void> openTxnDetail(
  BuildContext context,
  FinanceCubit cubit, {
  required String id,
  Future<Uint8List?> Function(String att)? receipt,
}) {
  final txn = cubit.state.data.txns[id];
  if (txn == null) return Future.value();
  return showAdaptiveSheet<void>(context, builder: (_) => _TxnDetail(cubit: cubit, id: id, txn: txn, receipt: receipt));
}

class _TxnDetail extends StatelessWidget {
  const _TxnDetail({required this.cubit, required this.id, required this.txn, this.receipt});
  final FinanceCubit cubit;
  final String id;
  final Txn txn;
  final Future<Uint8List?> Function(String att)? receipt;

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    if (!await confirm(context, title: l10n.financeDeleteTxnTitle, body: l10n.financeDeleteTxnBody, action: l10n.financeDelete)) return;
    if (!context.mounted) return;
    Navigator.pop(context);
    unawaited(cubit.delete(id));
  }

  void _edit(BuildContext context) {
    // the detail closes first, so the form is never stacked on it
    final outer = Navigator.of(context).context;
    Navigator.pop(context);
    unawaited(openTxnSheet(outer, cubit, id: id, receipt: receipt));
  }

  void _showReceipt(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder(
        future: receipt!(txn.att!),
        builder: (_, s) => s.data == null
            ? const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))
            : InteractiveViewer(child: Image.memory(s.data!, cacheWidth: 1440)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final muted = scheme.onSurfaceVariant;
    final x = txn;
    final color = catColor(x.cat);

    Widget row(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Icon(icon, size: 20, color: muted),
          Expanded(child: Text(text, style: t.textTheme.bodyLarge)),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 14,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
                          child: Icon(catIcon(x.cat), color: color),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(txnTitle(x), style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                              Text(catLabel(context, x.cat), style: t.textTheme.bodyMedium?.copyWith(color: muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${x.income ? '+' : '-'}${context.money(x.amount)}',
                      style: t.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: x.income ? incomeColor(t.brightness) : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    row(TablerIcons.calendar, dayLabel(context, DateTime.parse(x.at))),
                    if (x.method != null) row(TablerIcons.creditCard, methodLabel(context, x.method!)),
                    if (x.need != null) row(TablerIcons.scale, x.need! ? l10n.financeNeed : l10n.financeWant),
                    if (x.note?.isNotEmpty ?? false) row(TablerIcons.notes, x.note!),
                    if (x.tags.isNotEmpty) row(TablerIcons.tag, x.tags.map((g) => '#$g').join('  ')),
                    if (x.items.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(l10n.financeReceiptItems, style: t.textTheme.labelLarge),
                      for (final i in x.items)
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
                    if (x.att != null && receipt != null)
                      TextButton.icon(
                        onPressed: () => _showReceipt(context),
                        icon: const Icon(TablerIcons.receipt),
                        label: Text(l10n.financeViewReceipt),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _delete(context),
                  icon: Icon(TablerIcons.trash, size: 18, color: scheme.error),
                  label: Text(l10n.financeDelete, style: TextStyle(color: scheme.error)),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: () => _edit(context),
                  icon: const Icon(TablerIcons.pencil, size: 18),
                  label: Text(l10n.financeEdit),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
