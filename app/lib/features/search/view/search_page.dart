// One field over everything the app already holds in memory: conversations, agenda, to-dos, notes and money. Results
// come in groups, each with the matched part highlighted; a tap opens the item itself.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/group_card.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../agenda/data/agenda_repository.dart';
import '../../chat/data/sessions_repository.dart';
import '../../finance/data/finance_repository.dart';
import '../../notes/data/notes_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../data/search_index.dart';
import '../view/item_links.dart';
import 'widgets/highlighted.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// How many rows a group shows before "see all".
const _preview = 5;

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.sessions});

  /// The conversations to search; by default the account's (read once, then kept for every later query).
  final Future<List<SessionSummary>?> Function()? sessions;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _field = TextEditingController();
  String _query = '';
  List<SessionSummary> _sessions = const [];
  final _expanded = <SearchKind>{};

  @override
  void initState() {
    super.initState();
    final load = widget.sessions ?? context.read<SessionsRepository>().list;
    load().then((all) {
      if (mounted && all != null) setState(() => _sessions = all);
    });
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final q = _query.trim();
    // every store is in memory: this is a frame's work, no request
    final groups = q.isEmpty
        ? const <SearchGroup>[]
        : searchAll(
            q,
            sessions: _sessions,
            events: context.read<AgendaRepository>().snapshot ?? const {},
            todoLists: context.read<TodoRepository>().snapshot?.lists ?? const {},
            memos: context.read<NotesRepository>().snapshot ?? const {},
            finance: context.read<FinanceRepository>().snapshot,
          );
    return Scaffold(
      appBar: FadeAppBar(
        title: TextField(
          controller: _field,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _query = v),
          // a filled pill, as the composer: rounded, no line
          decoration: bareField(hintText: l10n.searchHint, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)).copyWith(
            filled: true,
            fillColor: t.colorScheme.surfaceContainer,
            prefixIcon: const Icon(TablerIcons.search, size: 20),
            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide.none),
            enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide.none),
            focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide.none),
          ),
        ),
      ),
      body: q.isEmpty
          ? EmptyState(icon: TablerIcons.search, title: l10n.searchIdleTitle, body: l10n.searchIdleBody)
          : groups.isEmpty
          ? EmptyState(icon: TablerIcons.searchOff, title: l10n.searchNoResultsTitle, body: l10n.searchNoResults(q))
          : Readable(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  for (final g in groups)
                    GroupCard(
                      label: '${_label(l10n, g.kind)} · ${g.hits.length}',
                      children: [
                        for (final hit in g.hits.take(_expanded.contains(g.kind) ? g.hits.length : _preview)) _HitRow(hit: hit, query: q),
                        if (g.hits.length > _preview)
                          ListTile(
                            title: Text(
                              _expanded.contains(g.kind) ? l10n.searchShowLess : l10n.searchSeeAll(g.hits.length),
                              style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary),
                            ),
                            onTap: () => setState(() => _expanded.contains(g.kind) ? _expanded.remove(g.kind) : _expanded.add(g.kind)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
    );
  }

  static String _label(AppLocalizations l, SearchKind kind) => switch (kind) {
    SearchKind.conversation => l.searchGroupConversations,
    SearchKind.agenda => l.searchGroupAgenda,
    SearchKind.todo => l.searchGroupTodo,
    SearchKind.note => l.searchGroupNotes,
    SearchKind.finance => l.searchGroupFinance,
  };
}

/// One result: the item, where it sits, and the way there.
class _HitRow extends StatelessWidget {
  const _HitRow({required this.hit, required this.query});

  final SearchHit hit;
  final String query;

  static IconData _icon(SearchKind kind) => switch (kind) {
    SearchKind.conversation => TablerIcons.messageCircle,
    SearchKind.agenda => TablerIcons.calendarEvent,
    SearchKind.todo => TablerIcons.checklist,
    SearchKind.note => TablerIcons.notes,
    SearchKind.finance => TablerIcons.wallet,
  };

  void _open(BuildContext context) {
    switch (hit.kind) {
      case SearchKind.conversation:
        openConversation(context, hit.conversationId!);
      case SearchKind.agenda:
        openAgendaDay(context, hit.at);
      case SearchKind.todo:
        openTodoTask(context, list: hit.list!, path: hit.path);
      case SearchKind.note:
        openNote(context, hit.noteId!);
      case SearchKind.finance:
        openFinance(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListTile(
      leading: Icon(_icon(hit.kind), size: 20),
      title: Highlighted(hit.title, query: query, style: t.textTheme.bodyLarge),
      subtitle: hit.subtitle.isEmpty
          ? null
          : Highlighted(
              hit.subtitle,
              query: query,
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
      onTap: () => _open(context),
    );
  }
}
