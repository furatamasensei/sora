// Content fading into the page colour at an edge, shown only while content is scrolled under that edge: at rest
// (scroll offset 0) there is nothing under it, so no fade.
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Whether a scroll's content is under its leading edge (the top of a normal list, the bottom of a reversed one) and
/// under its trailing edge.
({bool start, bool end}) scrolledUnder(ScrollMetrics m) => (start: m.extentBefore > 0, end: m.extentAfter > 0);

/// A strip at the top or bottom of a scroll area (inside a [Stack]) that fades content into the page colour; faded
/// in only while [shown] (content is scrolled under it).
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.top, required this.shown, this.color});
  final bool top;
  final bool shown;

  /// The surface the content fades into; the page colour when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? Theme.of(context).scaffoldBackgroundColor;
    return Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      height: fadeHeight,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: top ? pageFade(bg) : pageFade(bg, begin: Alignment.bottomCenter, end: Alignment.topCenter),
            ),
          ),
        ),
      ),
    );
  }
}

/// A scroll area in a sheet or dialog whose content fades out at the top and bottom while scrolled under that edge,
/// e.g. the fields above a sheet's pinned save button. Fades into the surrounding sheet's colour.
class FadedScroll extends StatefulWidget {
  const FadedScroll({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  State<FadedScroll> createState() => _FadedScrollState();
}

class _FadedScrollState extends State<FadedScroll> {
  final _edges = ValueNotifier((start: false, end: false));

  @override
  void dispose() {
    _edges.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetrics m) {
    _edges.value = scrolledUnder(m);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // the sheet's/dialog's own Material sets its colour explicitly
    final bg = context.findAncestorWidgetOfExactType<Material>()?.color;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onMetrics(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
        child: Stack(
          children: [
            SingleChildScrollView(padding: widget.padding, child: widget.child),
            ValueListenableBuilder(
              valueListenable: _edges,
              builder: (_, e, _) => EdgeFade(top: true, shown: e.start, color: bg),
            ),
            ValueListenableBuilder(
              valueListenable: _edges,
              builder: (_, e, _) => EdgeFade(top: false, shown: e.end, color: bg),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every page's top bar: an [AppBar] whose fade below shows only while the page's body is scrolled under it (the same
/// test the AppBar itself uses for its scrolled-under state, through the Scaffold's scroll observer).
class FadeAppBar extends StatefulWidget implements PreferredSizeWidget {
  const FadeAppBar({super.key, this.title, this.actions, this.leading, this.bottom});
  final Widget? title;
  final List<Widget>? actions;
  final Widget? leading;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  State<FadeAppBar> createState() => _FadeAppBarState();
}

class _FadeAppBarState extends State<FadeAppBar> {
  ScrollNotificationObserverState? _observer;
  GoRouterDelegate? _routerDelegate;
  bool _under = false;
  bool _routerCanPop = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_scrolled);
    _observer = ScrollNotificationObserver.maybeOf(context)?..addListener(_scrolled);
    final router = GoRouter.maybeOf(context);
    final nextDelegate = router?.routerDelegate;
    if (!identical(_routerDelegate, nextDelegate)) {
      _routerDelegate?.removeListener(_onRouteChange);
      _routerDelegate = nextDelegate;
      _routerDelegate?.addListener(_onRouteChange);
    }
    _routerCanPop = router?.canPop() ?? false;
  }

  @override
  void dispose() {
    _observer?.removeListener(_scrolled);
    _routerDelegate?.removeListener(_onRouteChange);
    super.dispose();
  }

  void _onRouteChange() {
    if (!mounted) return;
    final canPop = GoRouter.maybeOf(context)?.canPop() ?? false;
    if (canPop != _routerCanPop) setState(() => _routerCanPop = canPop);
  }

  void _scrolled(ScrollNotification n) {
    if (n is! ScrollUpdateNotification || !defaultScrollNotificationPredicate(n)) return;
    final m = n.metrics, edges = scrolledUnder(m);
    final under = switch (m.axisDirection) {
      AxisDirection.up => edges.end, // reversed: the top edge is the trailing one
      AxisDirection.down => edges.start,
      _ => _under, // a sideways scroll (chips, tabs) is not under the bar
    };
    if (under != _under) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    final canLocalPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final leading = widget.leading ??
        (!canLocalPop && _routerCanPop
            ? BackButton(
                onPressed: () {
                  if (router != null && router.canPop()) router.pop();
                },
              )
            : null);
    return AppBar(
      title: widget.title,
      actions: widget.actions,
      leading: leading,
      bottom: widget.bottom,
      shape: FadeBelow(Theme.of(context).scaffoldBackgroundColor, opacity: _under ? 1 : 0),
    );
  }
}
