import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_cubit.dart';
import '../../../../l10n/l10n.dart';
import '../../../auth/data/profile.dart';
import '../../../auth/view/widgets/avatar.dart';

/// Who made a task or a list: the owner's photo and name, or Sora's orb and name.
class CreatorChip extends StatelessWidget {
  const CreatorChip({super.key, this.by});
  final String? by;

  @override
  Widget build(BuildContext context) {
    final sora = by == 'sora';
    // the app always has AppCubit; tests that pump a page alone do not, so the avatar falls back to "Saya"
    final profile = _profile(context);
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 2, 7, 2),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CreatorAvatar(sora: sora, size: 14),
          const SizedBox(width: 4),
          Text(
            sora ? l10n.todoBySora : (profile?.name ?? l10n.todoByMe),
            style: TextStyle(fontSize: 10, height: 1.2, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Who made something, as a small picture: the owner's photo, or Sora's orb. The filter's "Dibuat oleh" uses it too.
class CreatorAvatar extends StatelessWidget {
  const CreatorAvatar({super.key, required this.sora, this.size = 14});
  final bool sora;
  final double size;

  @override
  Widget build(BuildContext context) => sora ? SoraOrb(size: size) : Avatar(_profile(context), radius: size / 2);
}

Profile? _profile(BuildContext context) {
  try {
    return context.select((AppCubit c) => c.state.profile);
  } catch (_) {
    return null;
  }
}

/// Sora's orb, still: a tiny radial gradient instead of the animated ring, so a row costs no CPU.
class SoraOrb extends StatelessWidget {
  const SoraOrb({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(colors: [Colors.white, Color(0xFF78E8D6), Color(0xFF4048FF)], stops: [0, 0.55, 1]),
    ),
  );
}
