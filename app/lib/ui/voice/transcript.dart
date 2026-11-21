import 'package:material_ui/material_ui.dart';

/// What speech-to-text hears, live while talking: plain text, 24 px, weight 500, centred, at most 350 px
/// wide. A new utterance pushes the previous one up and out (fade up); live partials of the same one
/// update in place.
class Transcript extends StatelessWidget {
  const Transcript(this.text, this.id, {super.key});
  final String text;
  final int id;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 350),
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [...previous, ?current]),
      transitionBuilder: (child, anim) {
        // in from below; the outgoing one plays the animation in reverse, so it rises on its way out
        final incoming = child.key == ValueKey(id);
        final slide = Tween(begin: Offset(0, incoming ? 0.6 : -0.6), end: Offset.zero).animate(anim);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: Text(
        text,
        key: ValueKey(id),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
      ),
    ),
  );
}
