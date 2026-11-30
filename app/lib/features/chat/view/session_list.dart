// The drawer's conversations: "Percakapan baru" and the account's stored ones, most recently active first (read each
// time the drawer opens). Hidden when the list cannot be read (signed out with own API keys, offline).
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../bloc/chat_cubit.dart';
import '../data/sessions_repository.dart';

class SessionList extends StatefulWidget {
  const SessionList({super.key});

  @override
  State<SessionList> createState() => _SessionListState();
}

class _SessionListState extends State<SessionList> {
  late final Future<List<SessionSummary>?> _list = context.read<SessionsRepository>().list();

  void _pick(VoidCallback act) {
    act();
    Navigator.pop(context); // the drawer
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatCubit>();
    final current = context.select((ChatCubit c) => c.state.session);
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(TablerIcons.edit),
          title: const Text('Percakapan baru'),
          onTap: () => _pick(chat.newChat),
        ),
        FutureBuilder(
          future: _list,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null || list.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Percakapan',
                    style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
                for (final s in list.take(20))
                  ListTile(
                    dense: true,
                    selected: s.id == current,
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_when(s.updated)),
                    onTap: () => _pick(() => chat.open(s.id)),
                  ),
              ],
            );
          },
        ),
        const Divider(),
      ],
    );
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

  /// "Hari ini 13.05", "Kemarin", "28 Nov".
  static String _when(int unix) {
    final d = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
    final now = DateTime.now();
    final day = DateTime(d.year, d.month, d.day), today = DateTime(now.year, now.month, now.day);
    final hm = '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';
    if (day == today) return 'Hari ini $hm';
    if (today.difference(day).inDays == 1) return 'Kemarin $hm';
    return '${d.day} ${_months[d.month - 1]}${d.year != now.year ? ' ${d.year}' : ''}';
  }
}
