// Staggered offstage warm-up for desktop sidebar workspaces: once startup prefetch warms memory, builds each heavy
// sidebar page once offstage (1 per idle slot) and drops it, so Dart JIT, fonts, and Impeller shaders are compiled
// before the user's first click. Zero network calls because ApiClient serves fresh in-memory snapshots.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/layout/window_size.dart';
import '../../../agenda/data/agenda_repository.dart';
import '../../../agenda/view/agenda_page.dart';
import '../../../automations/data/automations_repository.dart';
import '../../../automations/view/automations_page.dart';
import '../../../calendar/data/calendar_repository.dart';
import '../../../finance/data/finance_repository.dart';
import '../../../finance/view/finance_page.dart';
import '../../../integrations/data/connectors_repository.dart';
import '../../../integrations/data/integrations_repository.dart';
import '../../../integrations/view/integrations_page.dart';
import '../../../library/data/library_repository.dart';
import '../../../library/view/library_page.dart';
import '../../../notes/data/notes_repository.dart';
import '../../../notes/view/notes_page.dart';
import '../../../todo/data/todo_repository.dart';

class SidebarWarmup extends StatefulWidget {
  const SidebarWarmup({super.key});

  @override
  State<SidebarWarmup> createState() => _SidebarWarmupState();
}

class _SidebarWarmupState extends State<SidebarWarmup> {
  static bool _warmed = false;
  int _step = -1;
  Timer? _next;

  static bool _has<T>(BuildContext context) {
    try {
      context.read<T>();
      return true;
    } catch (_) {
      return false;
    }
  }

  List<Widget Function()> _pages(BuildContext context) => [
    if (_has<AgendaRepository>(context) && _has<TodoRepository>(context) && _has<CalendarRepository>(context))
      () => const AgendaPage(),
    if (_has<NotesRepository>(context)) () => const NotesPage(),
    if (_has<FinanceRepository>(context)) () => const FinancePage(),
    if (_has<LibraryRepository>(context) && _has<NotesRepository>(context)) () => const LibraryPage(),
    if (_has<IntegrationsRepository>(context) && _has<ConnectorsRepository>(context)) () => const IntegrationsPage(),
    if (_has<AutomationsRepository>(context)) () => const AutomationsPage(),
  ];

  @override
  void initState() {
    super.initState();
    if (_warmed) return;
    context.read<TodoRepository>().warm.then((_) {
      if (!mounted || _warmed) return;
      _next = Timer(const Duration(milliseconds: 1500), () {
        if (mounted && !_warmed) setState(() => _step = 0);
      });
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_warmed || _step < 0 || WindowSize.of(context) != WindowSize.expanded) return const SizedBox.shrink();
    final pages = _pages(context);
    if (_step >= pages.length) {
      _warmed = true;
      return const SizedBox.shrink();
    }
    final current = _step;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _step != current) return;
      _next?.cancel();
      _next = Timer(const Duration(milliseconds: 200), () {
        if (!mounted) return;
        if (current + 1 >= pages.length) {
          _warmed = true;
          setState(() => _step = -1);
        } else {
          setState(() => _step = current + 1);
        }
      });
    });
    return Offstage(
      child: TickerMode(
        enabled: false,
        child: KeyedSubtree(key: ValueKey('warmup-$current'), child: pages[current]()),
      ),
    );
  }
}
