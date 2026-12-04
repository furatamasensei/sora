// The bell at the drawer's top right, with how many reminders have not been seen yet. The count is rebuilt from the
// stores in memory when the drawer opens, on Sora's changes, and when the open page changes (so reading them clears it).
import 'dart:async';

import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../agenda/data/agenda_repository.dart';
import '../../../finance/data/finance_repository.dart';
import '../../../todo/data/todo_repository.dart';
import '../../data/reminder.dart';
import '../../data/reminder_store.dart';

class RemindersBadge extends StatefulWidget {
  const RemindersBadge({
    super.key,
    required this.controller,
    required this.location,
    required this.onOpen,
    this.store = const ReminderStore(),
  });

  final AdvancedDrawerController controller;

  /// The open page's path: its change means a page was opened or left, so the count may be out of date.
  final String location;
  final Future<void> Function() onOpen;
  final ReminderStore store;

  @override
  State<RemindersBadge> createState() => _RemindersBadgeState();
}

class _RemindersBadgeState extends State<RemindersBadge> {
  int _unread = 0;
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onDrawer);
    _changes = context.read<AgendaRepository>().changes.listen((_) => _refresh());
    _refresh();
  }

  @override
  void didUpdateWidget(RemindersBadge old) {
    super.didUpdateWidget(old);
    if (old.location != widget.location) _refresh();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onDrawer);
    _changes?.cancel();
    super.dispose();
  }

  void _onDrawer() {
    if (widget.controller.value.visible) _refresh();
  }

  Future<void> _refresh() async {
    final now = DateTime.now();
    final reminders = buildReminders(
      now: now,
      events: context.read<AgendaRepository>().snapshot ?? const {},
      todoLists: context.read<TodoRepository>().snapshot?.lists ?? const {},
      debts: context.read<FinanceRepository>().snapshot?.debts ?? const {},
    );
    final seen = await widget.store.seen();
    if (!mounted) return;
    final unread = reminders.where((r) => !seen.contains(r.id)).length;
    if (unread != _unread) setState(() => _unread = unread);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.shellNotifications,
    icon: Badge.count(
      count: _unread,
      isLabelVisible: _unread > 0,
      child: const Icon(TablerIcons.bell, size: 20),
    ),
    onPressed: () async {
      await widget.onOpen();
      await _refresh();
    },
  );
}
