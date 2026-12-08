import '../../../core/platform.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_cubit.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../../subscription/data/play_store.dart';
import '../../subscription/data/subscription_repository.dart';
import '../../subscription/view/plan_row.dart';
import '../../subscription/view/usage_row.dart';
import '../data/profile.dart';
import 'widgets/avatar.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Profile: who is signed in, the subscription and its usage, the account's pages, and signing out.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.select((AppCubit c) => c.state.profile);
    return Scaffold(
      appBar: FadeAppBar(title: Text(context.l10n.authProfileTitle)),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Header(p),
            const _Subscription(),
            _Group(
              children: [
                ListTile(
                  leading: const Icon(TablerIcons.gift),
                  title: Text(context.l10n.referralTitle),
                  subtitle: Text(context.l10n.referralRowSubtitle),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => context.push('/referral'),
                ),
                ListTile(
                  leading: const Icon(TablerIcons.settings),
                  title: Text(context.l10n.authSettingsRow),
                  subtitle: Text(context.l10n.authSettingsRowSubtitle),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => context.push('/settings'),
                ),
                // only a phone pairs with a computer
                if (isAndroid)
                  ListTile(
                    leading: const Icon(TablerIcons.deviceDesktop),
                    title: Text(context.l10n.authLinkComputer),
                    subtitle: Text(context.l10n.authLinkComputerSubtitle),
                    trailing: const Icon(TablerIcons.chevronRight),
                    onTap: () => context.push('/link-computer'),
                  ),
              ],
            ),
            _Group(
              children: [
                ListTile(
                  leading: Icon(TablerIcons.logout, color: Theme.of(context).colorScheme.error),
                  title: Text(context.l10n.authSignOut, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () => _signOut(context),
                ),
                ListTile(
                  leading: Icon(TablerIcons.trash, color: Theme.of(context).colorScheme.error),
                  title: Text(context.l10n.authDeleteAccount, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  subtitle: Text(context.l10n.authDeleteAccountSubtitle),
                  onTap: () => _deleteAccount(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Asked first: leaving closes this page and signs the account out.
  /// Typed word first, since nothing comes back; a renewing subscription is cancelled before the account can go.
  static Future<void> _deleteAccount(BuildContext context) async {
    final l = context.l10n;
    final typed = await askText(
      context,
      title: l.authDeleteAccountTitle,
      action: l.authDeleteAccount,
      hint: l.authDeleteAccountWord,
      body: l.authDeleteAccountBody(l.authDeleteAccountWord),
    );
    if (!context.mounted || typed == null) return;
    if (typed.trim().toUpperCase() != l.authDeleteAccountWord.toUpperCase()) return toast(context, l.authDeleteAccountMismatch);
    final r = await context.read<AppCubit>().deleteAccount();
    if (!context.mounted) return;
    if (r.ok) return context.canPop() ? context.pop() : context.go('/');
    if (r.status == 409) {
      toast(context, l.authDeleteAccountCancelFirst);
      if (isAndroid) {
        await launchUrl(Uri.parse('https://play.google.com/store/account/subscriptions'), mode: LaunchMode.externalApplication);
      }
      return;
    }
    toast(context, userError(l, r));
  }

  static Future<void> _signOut(BuildContext context) async {
    final ok = await confirm(
      context,
      title: context.l10n.authSignOutTitle,
      body: context.l10n.authSignOutBody,
      action: context.l10n.authSignOut,
    );
    if (!ok || !context.mounted) return;
    await context.read<AppCubit>().signOut();
    // the router's signed-out redirect (router.dart) normally closes the page and unmounts it; when it has not,
    // leave by pop, or by go when the wide window opened the page with go (nothing to pop)
    if (context.mounted) context.canPop() ? context.pop() : context.go('/');
  }
}

/// The account's photo, name and email; placeholder lines keep the header the same height while it loads.
class _Header extends StatelessWidget {
  const _Header(this.p);
  final Profile? p;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        children: [
          Avatar(p, radius: 44),
          const SizedBox(height: 16),
          Text(p?.name ?? context.l10n.authProfileLoading, style: t.textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(
            p?.email ?? context.l10n.authProfileMoment,
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Whether the subscription is open, this period's usage, and (on a phone) Play's own subscription page.
class _Subscription extends StatefulWidget {
  const _Subscription();

  @override
  State<_Subscription> createState() => _SubscriptionState();
}

class _SubscriptionState extends State<_Subscription> {
  // drawn from the last reads (prefetched at launch) while fresh ones are on their way
  late final _repo = context.read<SubscriptionRepository>();
  late final Future<void> _fresh = _read();

  /// Play's own page for the plan the account is on.
  static Uri _playManageUrl(String? tier, PaymentOptions? payments) => Uri.parse(
    'https://play.google.com/store/account/subscriptions'
    '?sku=${payments?.offer(tier ?? 'pro')?.play ?? storeProduct}&package=org.atomiklabs.sora',
  );
  Future<void> _read({bool force = false}) => Future.wait([
    force ? _repo.quota(force: true) : _repo.quota(),
    force ? _repo.payments(force: true) : _repo.payments(),
  ]);

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _fresh,
    builder: (context, snap) => ValueListenableBuilder<Quota?>(
      valueListenable: _repo.last,
      builder: (context, q, _) => ValueListenableBuilder<PaymentOptions?>(
        valueListenable: _repo.lastPayments,
        builder: (context, payments, _) {
          final status = q == null && snap.connectionState == ConnectionState.waiting
              ? context.l10n.authSubscriptionChecking
              : q == null
              ? context.l10n.authSubscriptionUnavailable
              : q.active
              ? context.l10n.authSubscriptionActive
              : context.l10n.authSubscriptionInactive;
          final external = payments?.manage == true;
          final credits =
              !isAndroid && q?.active == true && payments?.xendit.available == true && payments!.packs.isNotEmpty;
          return _Group(
            children: [
              ListTile(
                leading: const Icon(TablerIcons.creditCard),
                title: Text(context.l10n.authSubscriptionRow),
                subtitle: Text(status),
                trailing: q?.active == true
                    ? Icon(TablerIcons.circleCheckFilled, color: Theme.of(context).colorScheme.primary)
                    : null,
              ),
              const UsageRow(refresh: false), // read above
              const PlanRow(),
              if (credits)
                ListTile(
                  leading: const Icon(TablerIcons.plus),
                  title: Text(context.l10n.authCreditsRow),
                  subtitle: Text(context.l10n.authCreditsRowSubtitle),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => context.push('/credits'),
                ),
              if (!isAndroid && q?.active == true && external)
                ListTile(
                  leading: const Icon(TablerIcons.settings),
                  title: Text(context.l10n.authManageSubscription),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => _cancel(context, q!),
                ),
              if (isAndroid && q?.active == true)
                ListTile(
                  leading: const Icon(TablerIcons.settings),
                  title: Text(context.l10n.authManageSubscription),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => launchUrl(_playManageUrl(q?.tier, payments), mode: LaunchMode.externalApplication),
                ),
            ],
          );
        },
      ),
    ),
  );

  /// Asks first; the paid period stays open, only the next charge stops.
  Future<void> _cancel(BuildContext context, Quota q) async {
    final l = context.l10n;
    final date = q.reset == null
        ? ''
        : DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(q.reset!);
    final ok = await confirm(
      context,
      title: l.authCancelSubscriptionTitle,
      body: l.authCancelSubscriptionBody(date),
      action: l.authCancelSubscriptionAction,
    );
    if (!ok || !context.mounted) return;
    try {
      await _repo.cancel();
      await _read(force: true);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.authCancelSubscriptionDone)));
    } on SubscriptionError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(userError(l, e.response))));
    }
  }
}

/// A group of rows on one rounded surface, as on the settings page.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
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
        ],
      ),
    );
  }
}
