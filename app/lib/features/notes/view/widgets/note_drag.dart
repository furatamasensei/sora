import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// One entry of a card's hold menu; `danger` (delete) shows in the error colour.
typedef CardAction = ({IconData icon, String label, VoidCallback onTap, bool danger});

/// Moving the finger this far after the hold turns the menu into a drag.
const _dragSlop = 12.0;

/// A grid card that is also a drag source and a drop target. Holding it lifts it and opens [actions] beside it;
/// moving the finger closes the menu and drags the card. A right-click opens the menu too. Another card dropped on
/// it goes to [onDrop] when [accepts] says so; the card grows and tints while one hovers over it.
class DragCard extends StatefulWidget {
  const DragCard({super.key, required this.id, required this.actions, required this.accepts, required this.onDrop, required this.child});
  final String id;
  final List<CardAction> Function() actions;
  final bool Function(String dragged) accepts;
  final void Function(String dragged) onDrop;
  final Widget child;

  @override
  State<DragCard> createState() => _DragCardState();
}

class _DragCardState extends State<DragCard> with SingleTickerProviderStateMixin {
  final _menu = _Menu();
  Offset _moved = Offset.zero;

  /// A bump when something lands on it.
  late final _landed = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void dispose() {
    _menu.close(now: true);
    _landed.dispose();
    super.dispose();
  }

  Rect _rect() {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _openMenu() => _menu.open(context, _rect(), widget.actions());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, size) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => d.data != widget.id && widget.accepts(d.data),
        onAcceptWithDetails: (d) {
          _landed.forward(from: 0);
          widget.onDrop(d.data);
        },
        builder: (context, hovering, _) => GestureDetector(
          onSecondaryTap: _openMenu,
          child: LongPressDraggable<String>(
            data: widget.id,
            hapticFeedbackOnStart: true,
            onDragStarted: () {
              _moved = Offset.zero;
              _openMenu();
            },
            onDragUpdate: (d) {
              _moved += d.delta;
              if (_moved.distance > _dragSlop) _menu.close();
            },
            feedback: SizedBox(
              width: size.maxWidth,
              child: _Lifted(child: widget.child),
            ),
            childWhenDragging: AnimatedOpacity(opacity: 0.3, duration: const Duration(milliseconds: 150), child: widget.child),
            child: AnimatedBuilder(
              animation: _landed,
              builder: (context, child) => Transform.scale(
                // a short squash and back when a card lands on it
                scale: 1 + 0.06 * Curves.easeOut.transform((1 - (2 * _landed.value - 1).abs()).clamp(0, 1)),
                child: child,
              ),
              child: AnimatedScale(
                scale: hovering.isNotEmpty ? 1.05 : 1,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: Stack(
                  children: [
                    widget.child,
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: hovering.isNotEmpty ? scheme.primary.withValues(alpha: 0.12) : Colors.transparent,
                            border: Border.all(color: hovering.isNotEmpty ? scheme.primary : Colors.transparent, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The dragged card: grown a little and raised, easing in as it lifts.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Transform.scale(
      scale: 1 + 0.05 * t,
      child: Material(
        type: MaterialType.transparency,
        elevation: 8 * t,
        shadowColor: Colors.black54,
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
    ),
    child: child,
  );
}

/// The hold menu, in the overlay so it can show while the finger is still down (a route would end the drag).
class _Menu {
  OverlayEntry? _entry;
  final _key = GlobalKey<_MenuViewState>();

  void open(BuildContext context, Rect anchor, List<CardAction> actions) {
    close(now: true);
    final entry = OverlayEntry(
      builder: (_) => _MenuView(
        key: _key,
        anchor: anchor,
        actions: [
          for (final a in actions)
            (
              icon: a.icon,
              label: a.label,
              danger: a.danger,
              onTap: () {
                close();
                a.onTap();
              },
            ),
        ],
        onDismiss: close,
      ),
    );
    _entry = entry;
    Overlay.of(context).insert(entry);
  }

  /// Fades it out, or takes it away at once.
  void close({bool now = false}) {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    final view = _key.currentState;
    if (now || view == null) return entry.remove();
    view.hide().whenComplete(entry.remove);
  }
}

class _MenuView extends StatefulWidget {
  const _MenuView({super.key, required this.anchor, required this.actions, required this.onDismiss});
  final Rect anchor;
  final List<CardAction> actions;
  final VoidCallback onDismiss;

  @override
  State<_MenuView> createState() => _MenuViewState();
}

class _MenuViewState extends State<_MenuView> with SingleTickerProviderStateMixin {
  late final _show = AnimationController(vsync: this, duration: const Duration(milliseconds: 160), reverseDuration: const Duration(milliseconds: 120))
    ..forward();

  Future<void> hide() => _show.reverse();

  @override
  void dispose() {
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final curve = CurvedAnimation(parent: _show, curve: Curves.easeOutCubic);
    return Stack(
      children: [
        // a tap anywhere else closes it
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onDismiss)),
        CustomSingleChildLayout(
          delegate: _Beside(widget.anchor, MediaQuery.paddingOf(context)),
          child: FadeTransition(
            opacity: curve,
            child: ScaleTransition(
              scale: Tween(begin: 0.9, end: 1.0).animate(curve),
              child: Material(
                color: scheme.surfaceContainerHigh,
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                clipBehavior: Clip.antiAlias,
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final a in widget.actions)
                        InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            a.onTap();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Row(
                              children: [
                                Icon(a.icon, size: 20, color: a.danger ? scheme.error : scheme.onSurfaceVariant),
                                const SizedBox(width: 12),
                                Text(a.label, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: a.danger ? scheme.error : null)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Below the card, or above it when there is no room; kept on screen.
class _Beside extends SingleChildLayoutDelegate {
  _Beside(this.anchor, this.padding);
  final Rect anchor;
  final EdgeInsets padding;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(maxWidth: c.maxWidth - 32, maxHeight: c.maxHeight - 32);

  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = anchor.bottom + 8;
    final y = below + child.height <= size.height - padding.bottom - 16 ? below : anchor.top - 8 - child.height;
    final x = anchor.left.clamp(16.0, size.width - child.width - 16);
    return Offset(x, y.clamp(padding.top + 16, size.height - child.height - 16));
  }

  @override
  bool shouldRelayout(_Beside old) => old.anchor != anchor || old.padding != padding;
}

/// The area [Flip] cards measure their spots in (so scrolling, or the area sliding in, is no move).
class FlipArea extends StatefulWidget {
  const FlipArea({super.key, required this.child});
  final Widget child;

  @override
  State<FlipArea> createState() => _FlipAreaState();
}

class _FlipAreaState extends State<FlipArea> {
  /// Past its first frame: cards built from then on are new ones, which fade in. Those of the first frame show at
  /// once (the page opening, or a level sliding in as a whole).
  bool settled = false;

  @override
  void initState() {
    super.initState();
    // the first frame's cards measure in its post-frame callbacks; settled only after those
    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => settled = true));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Slides a grid card from where it was to where it is now when the grid re-flows, and fades it in when new.
/// `positions` remembers each card's spot in its [FlipArea].
class Flip extends StatefulWidget {
  const Flip({super.key, required this.id, required this.positions, required this.child});
  final String id;
  final Map<String, Offset> positions;
  final Widget child;

  @override
  State<Flip> createState() => _FlipState();
}

class _FlipState extends State<Flip> with TickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  late final _appear = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Offset _from = Offset.zero;

  @override
  void initState() {
    super.initState();
    if (context.findAncestorStateOfType<_FlipAreaState>()?.settled != true) _appear.value = 1;
  }

  @override
  void dispose() {
    _slide.dispose();
    _appear.dispose();
    super.dispose();
  }

  Offset get _offset => _from * (1 - Curves.easeOutCubic.transform(_slide.value));

  void _measure(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final grid = context.findAncestorStateOfType<_FlipAreaState>()?.context.findRenderObject();
    if (box == null || !box.attached || grid == null) return;
    final now = box.localToGlobal(Offset.zero, ancestor: grid);
    final before = widget.positions[widget.id];
    widget.positions[widget.id] = now;
    if (before == null) {
      if (!_appear.isAnimating && _appear.value == 0) _appear.forward();
    } else if ((before - now).distance > 1) {
      // from where it shows now (mid-slide too) to its new spot
      _from = before + _offset - now;
      _slide.forward(from: 0);
      _appear.value = 1; // moved, not new (a card dealt to the other column is a new widget)
    } else if (_appear.value == 0) {
      _appear.value = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    return AnimatedBuilder(
      animation: Listenable.merge([_slide, _appear]),
      builder: (context, child) {
        final a = Curves.easeOutCubic.transform(_appear.value);
        return Transform.translate(
          offset: _offset,
          child: Opacity(
            opacity: a,
            child: Transform.scale(scale: 0.92 + 0.08 * a, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}
