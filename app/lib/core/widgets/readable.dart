import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// A page's content kept to a readable width on a wide screen, as on a phone below it.
class Readable extends StatelessWidget {
  const Readable({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: wideLayout - 80), child: child),
  );
}
