import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../data/profile.dart';

/// The account's Google photo, or its initial while there is none.
class Avatar extends StatelessWidget {
  const Avatar(this.p, {super.key, required this.radius});
  final Profile? p;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final photo = p?.photo;
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.surfaceContainerHighest,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      child: p == null ? Icon(TablerIcons.user, size: radius) : Text(p!.name.characters.first.toUpperCase(), style: TextStyle(fontSize: radius * 0.9)),
    );
  }
}
