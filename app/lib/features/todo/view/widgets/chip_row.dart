import 'package:material_ui/material_ui.dart';

/// Chips on one line at their natural size: the row scrolls sideways (marquee) and fades
/// where content is cut off, instead of wrapping or shrinking.
class ChipRow extends StatefulWidget {
  const ChipRow({super.key, required this.children});
  final List<Widget> children;

  @override
  State<ChipRow> createState() => _ChipRowState();
}

class _ChipRowState extends State<ChipRow> {
  final _scroll = ScrollController();
  bool _overflows = false;
  bool _atStart = true;
  bool _atEnd = false;
  bool _autoplaying = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_sync);
    _checkOverflow();
  }

  @override
  void didUpdateWidget(ChipRow old) {
    super.didUpdateWidget(old);
    _checkOverflow();
  }

  @override
  void dispose() {
    _scroll.removeListener(_sync);
    _scroll.dispose();
    super.dispose();
  }

  void _checkOverflow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final o = _scroll.hasClients && _scroll.position.maxScrollExtent > 0.5;
      if (o != _overflows) setState(() => _overflows = o);
      _sync();
      if (o) _autoScroll();
    });
  }

  /// Scrolls the row to the end and back, like a marquee, about 30 px a second with a pause at each end.
  Future<void> _autoScroll() async {
    if (_autoplaying) return;
    _autoplaying = true;
    try {
      while (mounted && _overflows && _scroll.hasClients) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (!mounted || !_scroll.hasClients || !_overflows) break;
        final end = _scroll.position.maxScrollExtent;
        final ms = (end / 30 * 1000).round().clamp(400, 10000);
        try {
          await _scroll.animateTo(end, duration: Duration(milliseconds: ms), curve: Curves.easeInOut);
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          if (!mounted || !_scroll.hasClients || !_overflows) break;
          await _scroll.animateTo(0, duration: Duration(milliseconds: ms), curve: Curves.easeInOut);
        } catch (_) {
          break;
        }
      }
    } finally {
      _autoplaying = false;
    }
  }

  void _sync() {
    if (!mounted || !_scroll.hasClients) return;
    final overflows = _scroll.position.maxScrollExtent > 0.5;
    if (overflows != _overflows) {
      setState(() => _overflows = overflows);
      if (overflows) _autoScroll();
    }
    final start = _scroll.offset <= 0.5;
    final end = _scroll.offset >= _scroll.position.maxScrollExtent - 0.5;
    if (start != _atStart || end != _atEnd) {
      setState(() {
        _atStart = start;
        _atEnd = end;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fadeLeft = _overflows && !_atStart;
    final fadeRight = _overflows && !_atEnd;
    return SizedBox(
      width: double.infinity,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          colors: [
            fadeLeft ? Colors.transparent : Colors.black,
            Colors.black,
            Colors.black,
            fadeRight ? Colors.transparent : Colors.black,
          ],
          stops: const [0, 0.06, 0.94, 1],
        ).createShader(r),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in widget.children) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: c),
            ],
          ),
        ),
      ),
    );
  }
}
