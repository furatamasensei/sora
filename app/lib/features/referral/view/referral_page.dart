import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../bloc/referral_cubit.dart';
import '../data/referral_repository.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// Profile's "Ajak teman": the code to share, the friends it brought, the bonus it pays this period, and (while the
/// window is open) one friend's code to enter.
class ReferralPage extends StatelessWidget {
  const ReferralPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(create: (ctx) => ReferralCubit(ctx.read<ReferralRepository>())..load(), child: const _ReferralView());
}

class _ReferralView extends StatefulWidget {
  const _ReferralView();

  @override
  State<_ReferralView> createState() => _ReferralViewState();
}

class _ReferralViewState extends State<_ReferralView> {
  late final _cubit = context.read<ReferralCubit>();
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cubit.stream.listen((s) {
      if (!s.saved || !mounted) return;
      _code.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.referralSaved)));
    });
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// No share plugin is installed: the invite message goes to the clipboard instead.
  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.referralCopied)));
  }

  Future<void> _save() => _cubit.redeem(_code.text);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    return Scaffold(
      appBar: FadeAppBar(title: Text(l.referralTitle)),
      body: BlocBuilder<ReferralCubit, ReferralState>(
        builder: (context, s) {
          final info = s.info;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (info == null)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: s.status == LoadStatus.failed
                        ? Text(l.referralUnavailable, textAlign: TextAlign.center, style: t.textTheme.bodyMedium)
                        : const Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _Hero(code: info.code, onCopyCode: () => _copy(info.code), onShare: () => _copy(l.referralShareText(info.code))),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Stat(value: '${info.joined}', label: l.referralStatJoined, icon: TablerIcons.users),
                      const SizedBox(width: 12),
                      _Stat(value: '${info.paid}', label: l.referralStatPaid, icon: TablerIcons.userPlus),
                      const SizedBox(width: 12),
                      _Stat(value: '+${info.bonusPercent}%', label: l.referralStatBonus, icon: TablerIcons.confetti),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (info.entered)
                    _Group(
                      children: [
                        ListTile(
                          leading: Icon(TablerIcons.circleCheckFilled, color: t.colorScheme.primary),
                          title: Text(l.referralFriendCode(info.friendCode!)),
                          subtitle: Text(l.referralFriendCodeNote),
                        ),
                      ],
                    )
                  else if (info.canEnter)
                    _Enter(controller: _code, daysLeft: info.daysLeft, refusal: s.refusal, busy: s.busy, save: _save)
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 20, 8, 0),
                      child: Text(l.referralExpired, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The friend's code field, shown only while the account may still enter one.
class _Enter extends StatelessWidget {
  const _Enter({required this.controller, required this.daysLeft, required this.refusal, required this.busy, required this.save});
  final TextEditingController controller;
  final int daysLeft;
  final ApiResponse? refusal;
  final bool busy;
  final Future<void> Function() save;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.referralEnterTitle, style: t.textTheme.titleMedium),
          const SizedBox(height: 10),
          LabeledField(
            label: l.referralEnterHint,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 12,
                    onSubmitted: busy ? null : (_) => save(),
                    decoration: const InputDecoration(counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(onPressed: busy ? null : save, child: Text(l.referralEnterSave)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(l.referralEnterNote, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          if (daysLeft > 0) Text(l.referralDaysLeft(daysLeft), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          if (refusal != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(userError(l, refusal!), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
            ),
        ],
      ),
    );
  }
}

/// The top card: what inviting earns, the code (tap to copy) and the invite message button.
class _Hero extends StatelessWidget {
  const _Hero({required this.code, required this.onCopyCode, required this.onShare});
  final String code;
  final VoidCallback onCopyCode;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    final l = context.l10n;
    final on = c.onPrimaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.primaryContainer, c.tertiaryContainer]),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: on.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(TablerIcons.gift, color: on, size: 28),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l.referralHeadline,
              style: t.textTheme.headlineSmall?.copyWith(color: on, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(l.referralShareNote, style: t.textTheme.bodyMedium?.copyWith(color: on.withValues(alpha: 0.8))),
            const SizedBox(height: 20),
            Material(
              color: c.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onCopyCode,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.referralCodeLabel, style: t.textTheme.labelMedium?.copyWith(color: c.onSurfaceVariant)),
                            Text(
                              code,
                              style: t.textTheme.headlineMedium?.copyWith(
                                letterSpacing: 6,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(TablerIcons.copy, color: c.onSurfaceVariant, semanticLabel: l.referralCopied),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(icon: const Icon(TablerIcons.share), label: Text(l.referralCopy), onPressed: onShare),
            ),
          ],
        ),
      ),
    );
  }
}

/// One count under the card (friends joined, subscribed, bonus).
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.icon});
  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(color: t.colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: t.colorScheme.primary),
                const SizedBox(height: 10),
                Text(value, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  label,
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A group of rows on one rounded surface, as on the profile and settings pages.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        color: t.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, c) in children.indexed) ...[if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor), c],
          ],
        ),
      ),
    );
  }
}
