// Pieces the desktop and the phone draw alike, so Sora looks and behaves the same on both.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'main.dart' show themeMode;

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

/// Light/dark switch with the theme's icon (sun or moon) in its thumb.
class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: dark ? 'Mode gelap' : 'Mode terang',
      child: Switch(
        value: dark,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbIcon: WidgetStatePropertyAll(Icon(dark ? TablerIcons.moon : TablerIcons.sun)),
        onChanged: (on) => themeMode.value = on ? ThemeMode.dark : ThemeMode.light,
      ),
    );
  }
}

/// A light sweeping across the text, for "Sora is working on it" lines.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<Shimmer> createState() => ShimmerState();
}

class ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = cs.onSurfaceVariant, light = cs.primary;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) {
          final t = _c.value * 2 - 0.5; // the highlight travels from just before the start to past the end
          return LinearGradient(
            colors: [base, light, base],
            stops: [(t - 0.25).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.25).clamp(0.0, 1.0)],
          ).createShader(bounds);
        },
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Device icon: full opacity = connected, faded = not.
class DeviceIcon extends StatelessWidget {
  const DeviceIcon({super.key, required this.icon, required this.label, required this.on, this.detail});
  final IconData icon;
  final String label;
  final bool on;
  final String? detail;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label: ${on ? 'terhubung' : 'tidak terhubung'}${detail == null ? '' : ' ($detail)'}',
    child: AnimatedOpacity(
      opacity: on ? 1 : 0.3,
      duration: const Duration(milliseconds: 200),
      child: Icon(icon, size: 20),
    ),
  );
}
