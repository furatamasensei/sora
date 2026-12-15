// The signed-in app's frame. Expanded width: the menu is a panel beside whichever page is open. Narrower: just the
// page (home has its swipe drawer). It also holds what home and the panel share: the chat's cubit.
import 'dart:async';

import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_cubit.dart';
import '../../../core/analytics.dart';
import '../../../core/layout/window_size.dart';
import '../../chat/bloc/chat_cubit.dart';
import '../../chat/data/sessions_repository.dart';
import '../../viewer/viewer_cubit.dart';
import 'widgets/home_drawer.dart';

/// Lets the page's top bar collapse and reopen the expanded sidebar.
class SidebarToggle extends InheritedWidget {
  const SidebarToggle({super.key, required this.open, required this.onToggle, required super.child});

  final bool open;
  final VoidCallback onToggle;

  static SidebarToggle? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SidebarToggle>();

  @override
  bool updateShouldNotify(SidebarToggle oldWidget) => open != oldWidget.open;
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.location, required this.child, this.chat});

  /// The open page's path, so the panel marks it.
  final String location;
  final Widget child;

  /// The chat's cubit; null in the app (tests give one with a fake bridge: the real one needs the native library).
  final ChatCubit Function(BuildContext)? chat;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _sidebarDuration = Duration(milliseconds: 220);
  static const _sidebarCurve = Curves.easeOutCubic;

  // the panel never closes; the session list still wants a controller to listen to
  final _drawer = AdvancedDrawerController();
  Timer? _refreshTimer;
  bool _sidebarOpen = true;

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _refreshTimer?.cancel();
      final loc = widget.location;
      _refreshTimer = Timer(const Duration(milliseconds: 120), () {
        if (mounted) context.read<AppCubit>().refreshForLocation(loc);
      });
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _drawer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final panel = WindowSize.of(context) == WindowSize.expanded;
    return BlocProvider(
      // what is open in the viewer panel, shared by the chat and its own page
      create: (_) => ViewerCubit(),
      child: BlocProvider(
        // every app start opens a new, empty conversation (old ones are in the menu)
        create:
            widget.chat ??
            (context) => ChatCubit(rate: context.read<SessionsRepository>().rate, analytics: context.read<Analytics>()),
        child: panel
            ? SidebarToggle(
                open: _sidebarOpen,
                onToggle: () => setState(() => _sidebarOpen = !_sidebarOpen),
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: _sidebarDuration,
                        curve: _sidebarCurve,
                        width: _sidebarOpen ? 288 : 0,
                        clipBehavior: Clip.hardEdge,
                        decoration: const BoxDecoration(),
                        child: IgnorePointer(
                          ignoring: !_sidebarOpen,
                          child: TickerMode(
                            enabled: _sidebarOpen,
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: 288,
                              maxWidth: 288,
                              child: HomeDrawer(controller: _drawer, permanent: true, location: widget.location),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: AnimatedContainer(
                          duration: _sidebarDuration,
                          curve: _sidebarCurve,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: _sidebarOpen
                                ? const BorderRadius.horizontal(left: Radius.circular(28))
                                : BorderRadius.zero,
                          ),
                          child: widget.child,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : widget.child,
      ),
    );
  }
}
