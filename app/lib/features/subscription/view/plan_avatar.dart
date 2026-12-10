import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../auth/data/profile.dart';
import '../../auth/view/widgets/avatar.dart';
import '../data/subscription_repository.dart';
import 'usage_row.dart';

/// The account's avatar dressed for its plan: a paid plan rings it in metal and names the plan in a badge under it;
/// Free (or no repository, as in a widget test) shows the plain avatar.
class PlanAvatar extends StatelessWidget {
  const PlanAvatar(this.p, {super.key, required this.radius});
  final Profile? p;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final SubscriptionRepository repo;
    try {
      repo = context.read<SubscriptionRepository>();
    } on ProviderNotFoundException {
      return Avatar(p, radius: radius);
    }
    return ValueListenableBuilder<Quota?>(
      valueListenable: repo.last,
      builder: (context, q, _) {
        final tier = q?.active == true ? q!.tier : 'free';
        return PlanRing(tier: tier, radius: radius, child: Avatar(p, radius: radius));
      },
    );
  }
}

/// A metal ring around [child] (an avatar of [radius]) and the plan's badge over its lower edge; nothing for Free.
class PlanRing extends StatelessWidget {
  const PlanRing({super.key, required this.tier, required this.radius, required this.child});
  final String tier;
  final double radius;
  final Widget child;

  /// Each paid plan's metal, light to dark around the ring: silver, gold, then an iridescent platinum.
  static List<Color>? metal(String tier) => switch (tier) {
    'pro' => const [Color(0xFFF4F5F7), Color(0xFF9AA0A8), Color(0xFFE3E6EA), Color(0xFF6F757D), Color(0xFFF4F5F7)],
    'max' => const [Color(0xFFFFF1C2), Color(0xFFC8962E), Color(0xFFFFE08A), Color(0xFF8C6418), Color(0xFFFFF1C2)],
    'ultra' => const [Color(0xFFF3E9FF), Color(0xFF9C8CC9), Color(0xFFE6F3FF), Color(0xFF7D6FA8), Color(0xFFFFE9F4), Color(0xFFF3E9FF)],
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final colors = metal(tier);
    if (colors == null) return child;
    final ring = (radius * 0.14).clamp(2.0, 5.0);
    final gap = (radius * 0.06).clamp(1.0, 3.0);
    final badgeFont = (radius * 0.42).clamp(7.0, 13.0);
    final surface = Theme.of(context).colorScheme.surface;
    return Semantics(
      label: planName(context.l10n, tier),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Container(
            padding: EdgeInsets.all(ring),
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: colors)),
            child: Container(
              padding: EdgeInsets.all(gap),
              decoration: BoxDecoration(shape: BoxShape.circle, color: surface),
              child: child,
            ),
          ),
          // the badge sits on the ring's lower edge, half outside it, so the row's height stays the avatar's
          Positioned(
            bottom: -badgeFont * 0.7,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: badgeFont * 0.6, vertical: badgeFont * 0.12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                border: Border.all(color: surface, width: (badgeFont * 0.14).clamp(1.0, 2.0)),
              ),
              child: Text(
                planName(context.l10n, tier).toUpperCase(),
                style: TextStyle(
                  fontSize: badgeFont,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: badgeFont * 0.08,
                  color: const Color(0xFF1B1C1F),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
