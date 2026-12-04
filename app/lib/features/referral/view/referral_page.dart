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
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => ReferralCubit(ctx.read<ReferralRepository>())..load(),
    child: const _ReferralView(),
  );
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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                    child: Text(l.referralShareNote, style: t.textTheme.bodyMedium),
                  ),
                  _Group(
                    children: [
                      ListTile(
                        leading: const Icon(TablerIcons.gift),
                        title: Text(
                          info.code,
                          style: t.textTheme.headlineSmall?.copyWith(
                            letterSpacing: 4,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        subtitle: Text(l.referralCodeLabel),
                        trailing: IconButton(
                          tooltip: l.referralCopied,
                          icon: const Icon(TablerIcons.copy),
                          onPressed: () => _copy(info.code),
                        ),
                      ),
                      ListTile(
                        leading: const Icon(TablerIcons.users),
                        title: Text(l.referralJoined(info.joined)),
                      ),
                      ListTile(
                        leading: const Icon(TablerIcons.userPlus),
                        title: Text(l.referralPaid(info.paid)),
                      ),
                      ListTile(
                        leading: const Icon(TablerIcons.confetti),
                        title: Text(l.referralBonusCurrent(info.bonusPercent)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FilledButton.icon(
                    icon: const Icon(TablerIcons.share),
                    label: Text(l.referralCopy),
                    onPressed: () => _copy(l.referralShareText(info.code)),
                  ),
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
                    _Enter(
                      controller: _code,
                      daysLeft: info.daysLeft,
                      refusal: s.refusal,
                      busy: s.busy,
                      save: _save,
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 20, 8, 0),
                      child: Text(
                        l.referralExpired,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                      ),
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
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.referralEnterTitle, style: t.textTheme.titleMedium),
          const SizedBox(height: 10),
          LabeledField(
            label: l.referralEnterHint,
            child: TextField(
              controller: controller,
              textCapitalization: TextCapitalization.characters,
              maxLength: 12,
              decoration: const InputDecoration(counterText: ''),
            ),
          ),
          Text(
            l.referralEnterNote,
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          if (daysLeft > 0)
            Text(
              l.referralDaysLeft(daysLeft),
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          if (refusal != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(userError(l, refusal!), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
            ),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : save, child: Text(l.referralEnterSave)),
        ],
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
            for (final (i, c) in children.indexed) ...[
              if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor),
              c,
            ],
          ],
        ),
      ),
    );
  }
}
