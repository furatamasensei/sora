// The drawer's stored conversations, most recently active first and grouped by when ("Hari ini", "Kemarin", ...),
// read again each time the drawer opens. Hidden when the list cannot be read (signed out with own API keys, offline).
import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../home/view/widgets/home_drawer.dart' show DrawerTile;
import '../bloc/chat_cubit.dart';
import '../data/sessions_repository.dart';

class SessionList extends StatefulWidget {
  const SessionList({super.key, required this.drawer});
  final AdvancedDrawerController drawer;

  @override
  State<SessionList> createState() => _SessionListState();
}

class _SessionListState extends State<SessionList> {
  late Future<List<SessionSummary>?> _list = context.read<SessionsRepository>().list();

  @override
  void initState() {
    super.initState();
    widget.drawer.addListener(_opened);
  }

  @override
  void dispose() {
    widget.drawer.removeListener(_opened);
    super.dispose();
  }

  // the drawer stays built behind the screen: read the list again whenever it opens
  bool _wasOpen = false;
  void _opened() {
    final open = widget.drawer.value.visible;
    if (open && !_wasOpen) {
      setState(() {
        _list = context.read<SessionsRepository>().list();
      });
    }
    _wasOpen = open;
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatCubit>();
    final current = context.select((ChatCubit c) => c.state.session);
    final t = Theme.of(context);
    return FutureBuilder(
      future: _list,
      builder: (context, snap) {
        final list = snap.data;
        if (list == null || list.isEmpty) return const SizedBox.shrink();
        String? group;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in list) ...[
              if (groupOf(s.updated, DateTime.now()) case final g when g != group) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
                  child: Text(
                    group = g,
                    style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
              DrawerTile(
                title: s.title,
                selected: s.id == current,
                onTap: () {
                  chat.open(s.id);
                  widget.drawer.hideDrawer();
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The heading a conversation last active at `unix` (seconds) goes under.
String groupOf(int unix, DateTime now) {
  final d = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return 'Hari ini';
  if (days == 1) return 'Kemarin';
  if (days < 7) return '7 hari terakhir';
  if (days < 30) return '30 hari terakhir';
  return 'Lebih lama';
}
