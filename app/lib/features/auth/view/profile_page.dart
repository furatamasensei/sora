import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_cubit.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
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
      appBar: AppBar(title: const Text('Profil')),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Header(p),
            const _Subscription(),
            _Group(
              title: 'Akun',
              children: [
                ListTile(
                  leading: const Icon(TablerIcons.settings),
                  title: const Text('Pengaturan'),
                  subtitle: const Text('Tema, perangkat, dan suara Sora'),
                  trailing: const Icon(TablerIcons.chevronRight),
                  onTap: () => context.push('/settings'),
                ),
                // only a phone pairs with a computer
                if (Platform.isAndroid)
                  ListTile(
                    leading: const Icon(TablerIcons.deviceDesktop),
                    title: const Text('Hubungkan komputer'),
                    subtitle: const Text('Pakai Sora di laptop dengan akun ini'),
                    trailing: const Icon(TablerIcons.chevronRight),
                    onTap: () => context.push('/link-computer'),
                  ),
              ],
            ),
            _Group(
              children: [
                ListTile(
                  leading: Icon(TablerIcons.logout, color: Theme.of(context).colorScheme.error),
                  title: Text('Keluar', style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
      title: 'Keluar dari Sora?',
      body: 'Kamu bisa masuk lagi kapan saja dengan akun Google yang sama.',
      action: 'Keluar',
    );
    if (!ok || !context.mounted) return;
    context.pop();
    context.read<AppCubit>().signOut();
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
          Text(p?.name ?? 'Memuat profil…', style: t.textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(
            p?.email ?? 'Sebentar…',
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
  // one read for the status row: the usage row reads the same quota itself
  late final Future<Quota?> _quota = context.read<SubscriptionRepository>().quota();

  static final _manageUrl = Uri.parse(
    'https://play.google.com/store/account/subscriptions?sku=$storeProduct&package=org.atomiklabs.sora',
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Quota?>(
    future: _quota,
    builder: (context, snap) {
      final q = snap.data;
      final status = snap.connectionState == ConnectionState.waiting
          ? 'Memeriksa…'
          : q == null
          ? 'Tidak bisa dimuat'
          : q.active
          ? 'Aktif'
          : 'Belum aktif';
      return _Group(
        children: [
          ListTile(
            leading: const Icon(TablerIcons.creditCard),
            title: const Text('Langganan'),
            subtitle: Text(status),
            trailing: q?.active == true ? Icon(TablerIcons.circleCheckFilled, color: Theme.of(context).colorScheme.primary) : null,
          ),
          const UsageRow(),
          if (Platform.isAndroid && q?.active == true)
            ListTile(
              leading: const Icon(TablerIcons.settings),
              title: const Text('Kelola langganan'),
              trailing: const Icon(TablerIcons.chevronRight),
              onTap: () => launchUrl(_manageUrl, mode: LaunchMode.externalApplication),
            ),
        ],
      );
    },
  );
}

/// A titled group of rows on one rounded surface, as on the settings page.
class _Group extends StatelessWidget {
  const _Group({this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(title!, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
            ),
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
