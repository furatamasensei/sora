import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../home/view/widgets/home_drawer.dart' show DrawerTile;
import '../data/subscription_repository.dart';
import 'tier_badge.dart';

/// A row only paid plans open: a Free account sees the badge and opens the plans page instead (specs/024).
class PaidRow extends StatelessWidget {
  const PaidRow({
    super.key,
    required this.icon,
    required this.title,
    required this.path,
    required this.selected,
    required this.open,
  });
  final IconData icon;
  final String title;
  final String path;
  final bool selected;

  /// Opens a page by path.
  final void Function(String path) open;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Quota?>(
    valueListenable: context.read<SubscriptionRepository>().last,
    builder: (context, q, _) {
      final locked = q?.tier == 'free';
      return DrawerTile(
        icon: icon,
        title: title,
        selected: selected,
        trailing: locked ? const TierBadge() : null,
        onTap: () => open(locked ? '/plan' : path),
      );
    },
  );
}