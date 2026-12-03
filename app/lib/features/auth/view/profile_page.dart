import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_cubit.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../subscription/data/play_store.dart';
import '../../subscription/data/subscription_repository.dart';
import '../../subscription/view/usage_row.dart';
import '../data/profile.dart';
import 'widgets/avatar.dart';

/// Profile: who is signed in, the subscription and its usage, the account's pages, and signing out.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.select((AppCubit c) => c.state.profile);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.authProfileTitle)),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Header(p),
            const _Subscription(),
            _Group(
              children: [
                ListTile(
                  leading: const Icon(TablerIcons.settings),
                  title: Text(context.l10n.authSettingsRow),
                  subtitle: Text(context.l10n.authSettingsRowSubtitle),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => context.push('/settings'),
                ),
                // only a phone pairs with a computer
                if (Platform.isAndroid)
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
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Asked first: leaving closes this page and signs the account out.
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
  // drawn from the last read (prefetched at launch) while a fresh one is on its way; the usage row draws the same
  late final _repo = context.read<SubscriptionRepository>();
  late final Future<Quota?> _fresh = _repo.quota();

  static final _manageUrl = Uri.parse(
    'https://play.google.com/store/account/subscriptions?sku=$storeProduct&package=org.atomiklabs.sora',
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Quota?>(
    future: _fresh,
    builder: (context, snap) => ValueListenableBuilder<Quota?>(
      valueListenable: _repo.last,
      builder: (context, q, _) {
        final status = q == null && snap.connectionState == ConnectionState.waiting
            ? context.l10n.authSubscriptionChecking
            : q == null
            ? context.l10n.authSubscriptionUnavailable
            : q.active
            ? context.l10n.authSubscriptionActive
            : context.l10n.authSubscriptionInactive;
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
            if (Platform.isAndroid && q?.active == true)
              ListTile(
                leading: const Icon(TablerIcons.settings),
                title: Text(context.l10n.authManageSubscription),
                trailing: const Icon(TablerIcons.chevronRight),
                onTap: () => launchUrl(_manageUrl, mode: LaunchMode.externalApplication),
              ),
          ],
        );
      },
    ),
  );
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
