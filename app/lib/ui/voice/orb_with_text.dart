import 'package:material_ui/material_ui.dart';

/// The orb with its text below, centred as one group: when text appears it pushes the orb up, and the orb
/// glides back to dead centre when it goes (height animated, text cross-faded).
class OrbWithText extends StatelessWidget {
  const OrbWithText({super.key, required this.orb, required this.children});
  final Widget orb;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        orb,
        AnimatedSize(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 350,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: children.isEmpty
                  ? const SizedBox(key: ValueKey('none'), width: 350)
                  : Padding(
                      key: const ValueKey('text'),
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(spacing: 16, children: children),
                    ),
            ),
          ),
        ),
      ],
    ),
  );
}
