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
  // the panel never closes; the session list still wants a controller to listen to
  final _drawer = AdvancedDrawerController();
  Timer? _refreshTimer;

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
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Row(
                  children: [
                    SizedBox(
                      width: 288,
                      child: HomeDrawer(controller: _drawer, permanent: true, location: widget.location),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.horizontal(left: Radius.circular(28)),
                        child: widget.child,
                      ),
                    ),
                  ],
                ),
              )
            : widget.child,
      ),
    );
  }
}
