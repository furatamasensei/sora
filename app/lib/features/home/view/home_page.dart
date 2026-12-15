// Sora's home on every device: a chat with Sora (text by default, voice from the mic button). What differs per
// platform (permissions, the brain) comes from the `Engine`; the flow before it (sign-in,
// onboarding) is the app cubit's. Only the small parts that follow Sora's live state (the orb, notices, voice mode)
// listen to the engine's ~10 snapshots a second; the chat has its own cubit.
import 'dart:math' as math;

import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/window_size.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/native_text.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../chat/bloc/chat_cubit.dart';
import '../../chat/view/chat_view.dart';
import '../../todo/view/todo_lists_page.dart';
import '../../viewer/viewer_panel.dart';
import 'home_shell.dart';
import 'widgets/enroll_view.dart';
import 'widgets/home_drawer.dart';

/// The chat page. The menu, the chat's cubit and the permissions prompt live in [HomeShell] around it.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => BlocSelector<EngineCubit, EngineState, bool>(
    selector: (s) => s.view != null && s.view!.enrollStep > 0 && s.view!.aiMissing.isEmpty,
    builder: (context, enrolling) => enrolling
        ? BlocBuilder<EngineCubit, EngineState>(
            builder: (context, s) => EnrollView(state: s, engine: context.read<EngineCubit>().engine),
          )
        : const _Home(),
  );
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  /// The menu behind the screen: the screen shrinks and slides aside to show it.
  final _drawer = AdvancedDrawerController();

  @override
  void dispose() {
    _drawer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Expanded: the menu is a panel beside every page (HomeShell), so home is just the screen.
    final panel = WindowSize.of(context) == WindowSize.expanded;
    if (panel) return _screen(menu: false);
    return ValueListenableBuilder(
      valueListenable: _drawer,
      // Back closes the menu first
      builder: (context, v, child) => PopScope(
        canPop: !v.visible,
        onPopInvokedWithResult: (popped, _) => popped ? null : _drawer.hideDrawer(),
        child: child!,
      ),
      child: SlidingDrawer(controller: _drawer, drawer: HomeDrawer(controller: _drawer), child: _screen(menu: true)),
    );
  }

  Widget _screen({required bool menu}) => Scaffold(
    body: SafeArea(
      child: Stack(
        children: [
          Column(
            children: [
              _TopBar(drawer: _drawer, menu: menu),
              Expanded(child: ViewerHost(chat: const ChatView(empty: _Greeting()))),
            ],
          ),
          const _Notice(),
          // the to-do page built once offstage, so its first open has no delay
          const TodoWarmup(),
        ],
      ),
    ),
  );
}

/// Home's menu drawer: the package's look, but the drag is ours, because its handler settles on distance alone (a short
/// fling snaps back) and runs the drag through its curve, so a few pixels already yank the screen aside.
class SlidingDrawer extends StatefulWidget {
  const SlidingDrawer({super.key, required this.controller, required this.drawer, required this.child});

  final AdvancedDrawerController controller;
  final Widget drawer;
  final Widget child;

  @override
  State<SlidingDrawer> createState() => _SlidingDrawerState();
}

class _SlidingDrawerState extends State<SlidingDrawer> with SingleTickerProviderStateMixin {
  /// How far the screen slides over the menu; the drag needs the same number the layout uses.
  static const _ratio = 0.78;

  /// A release faster than this settles the way it was thrown, whatever the distance.
  static const _fling = 320.0;

  static const _settle = Duration(milliseconds: 220);

  late final _anim = _EasedAnimation(vsync: this, value: widget.controller.value.visible ? 1 : 0);

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  // the first update lands on the current value, which stops the animation and takes the screen from there
  void _update(DragUpdateDetails d) {
    final travel = MediaQuery.sizeOf(context).width * _ratio;
    _anim.value = (_anim.value + d.primaryDelta! / travel).clamp(0.0, 1.0);
  }

  void _end(DragEndDetails d) {
    final vx = d.primaryVelocity ?? 0;
    _settleOn(vx.abs() > _fling ? vx > 0 : _anim.value >= 0.5);
  }

  void _settleOn(bool open) => open ? widget.controller.showDrawer() : widget.controller.hideDrawer();

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragUpdate: _update,
    onHorizontalDragEnd: _end,
    onHorizontalDragCancel: () => _settleOn(_anim.value >= 0.5),
    child: AdvancedDrawer(
      controller: widget.controller,
      animationController: _anim,
      disabledGestures: true,
      animationDuration: _settle,
      backdropColor: Theme.of(context).colorScheme.surfaceContainerLow, // the cards' colour
      openRatio: _ratio,
      // no scaling: a scaled page re-rasterized every glyph each frame (CreateGlyphAtlas 11-20 ms, profiled)
      openScale: 1,
      initialDrawerScale: 1,
      // no shadow: a 24 px blur under the whole sliding page cost 19-26 ms of raster a frame (profiled), past the
      // 16.7 ms budget; the rounded page on the darker backdrop still reads as lifted
      childDecoration: const BoxDecoration(borderRadius: BorderRadius.all(Radius.circular(28))),
      // AdvancedDrawer keeps the menu built while closed: its live orb ticked and repainted 120 times a second off
      // screen (measured: raster 50 % + UI 44 % of a core on an idle chat), so it only ticks while the menu shows
      drawer: AnimatedBuilder(
        animation: _anim,
        builder: (_, drawer) => TickerMode(enabled: _anim.value > 0, child: drawer!),
        child: widget.drawer,
      ),
      child: widget.child,
    ),
  );
}

/// Short and eased from wherever the finger left it; the plain [AnimationController.forward]/[reverse] run it linear.
class _EasedAnimation extends AnimationController {
  _EasedAnimation({required super.vsync, super.value});

  @override
  TickerFuture forward({double? from}) => animateTo(1, curve: Curves.easeOutCubic);

  @override
  TickerFuture reverse({double? from}) => animateBack(0, curve: Curves.easeOutCubic);
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.drawer, required this.menu});
  final AdvancedDrawerController drawer;

  /// Compact and medium: the menu button; expanded: the panel is always there.
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final sidebar = SidebarToggle.maybeOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        // the chat column's left edge, so the title lines up with the messages below it
        final columnLeft = 16 + math.max(0.0, (box.maxWidth - 32 - chatColumnMaxWidth) / 2);
        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
          child: Row(
            children: [
              if (menu)
                IconButton(
                  tooltip: context.l10n.shellMenu,
                  icon: const Icon(TablerIcons.menu2, size: 20),
                  onPressed: drawer.showDrawer,
                )
              else if (sidebar != null)
                SizedBox(
                  width: math.max(columnLeft - 4, 36),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: context.l10n.shellMenu,
                    icon: Icon(
                      sidebar.open ? TablerIcons.layoutSidebarLeftCollapse : TablerIcons.layoutSidebarLeftExpand,
                      size: 20,
                    ),
                    onPressed: sidebar.onToggle,
                  ),
                ),
              // the conversation's title, written by Sora after her first answer (Sora's logo is in the menu)
              Expanded(
                child: BlocSelector<ChatCubit, ChatState, String>(
                  selector: (s) => s.title,
                  builder: (context, title) => AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                    child: Text(
                      title,
                      key: ValueKey(title),
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The empty chat: a greeting, or why Sora is not ready yet.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) => BlocBuilder<EngineCubit, EngineState>(
    buildWhen: (a, b) => a.view?.aiMissing != b.view?.aiMissing || a.blocked != b.blocked,
    builder: (context, s) {
      final t = Theme.of(context).textTheme;
      final v = s.view;
      final note = v != null && v.aiMissing.isNotEmpty ? v.aiHint : s.blocked;
      return Padding(
        // half the gap it had under the orb: the greeting read as apart from Sora
        padding: const EdgeInsets.fromLTRB(32, 16, 32, 32),
        child: Text(
          note.isNotEmpty ? note : context.l10n.shellGreeting,
          style: note.isNotEmpty ? t.bodyMedium : t.headlineSmall,
          textAlign: TextAlign.center,
        ),
      );
    },
  );
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) => BlocSelector<EngineCubit, EngineState, String>(
    selector: (s) => s.view?.notice ?? '',
    builder: (context, notice) => notice.isEmpty
        ? const SizedBox.shrink()
        : Positioned(
            top: 56,
            left: 16,
            right: 16,
            child: Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(TablerIcons.alertCircle),
                title: Text(nativeText(context.l10n, notice)),
                trailing: IconButton(
                  icon: const Icon(TablerIcons.x),
                  onPressed: context.read<EngineCubit>().engine.clearNotice,
                ),
              ),
            ),
          ),
  );
}
