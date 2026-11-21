import 'package:material_ui/material_ui.dart';

/// A single-line name. While it fits it stays still; when it is too long it scrolls back and forth
/// (a marquee) instead of wrapping onto a second line.
class MarqueeText extends StatefulWidget {
  const MarqueeText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> with SingleTickerProviderStateMixin {
  // about 30 px a second, like a gentle ticker
  static const _speed = 30.0;

  late final _scroll = AnimationController(vsync: this);
  bool _running = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _run(bool run) {
    if (run == _running) return;
    _running = run;
    // a frame later: build must not start an animation itself
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      run ? _scroll.repeat(reverse: true) : _scroll.stop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final distance = painter.size.width - box.maxWidth;
        if (distance <= 0 || !box.maxWidth.isFinite) {
          _run(false);
          return Text(widget.text, style: style, maxLines: 1, overflow: TextOverflow.clip);
        }
        final ms = (distance / _speed * 1000).round() + 1200;
        if (_scroll.duration != Duration(milliseconds: ms)) _scroll.duration = Duration(milliseconds: ms);
        _run(true);
        return ClipRect(
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (context, child) => Transform.translate(
              offset: Offset(-distance * Curves.easeInOut.transform(_scroll.value), 0),
              child: child,
            ),
            child: Text(widget.text, style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
          ),
        );
      },
    );
  }
}
