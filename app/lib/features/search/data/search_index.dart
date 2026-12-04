// Everything one search covers, matched without case or accents (pure, so the matching and the grouping are tested
// without a screen). Every store is already in memory: a query answers at once, with no request of its own.
import 'package:equatable/equatable.dart';

import '../../agenda/data/agenda_repository.dart';
import '../../chat/data/sessions_repository.dart';
import '../../finance/data/fin_stats.dart' show rupiah, txnTitle;
import '../../finance/data/txn.dart';
import '../../notes/data/memo.dart';
import '../../todo/data/todo_item.dart';
import '../../todo/bloc/todo_lists_cubit.dart' show inboxList;

/// What a result is, and so where a tap on it goes.
enum SearchKind { conversation, agenda, todo, note, finance }

/// Latin letters that a search should treat as their plain form. One character each, so the highlight keeps the
/// text's own indices.
const _plain = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
  'ç': 'c', 'ć': 'c', 'č': 'c',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'į': 'i', 'ı': 'i',
  'ñ': 'n', 'ń': 'n', 'ň': 'n',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o', 'ő': 'o',
  'ś': 's', 'š': 's', 'ş': 's', 'ß': 's',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u', 'ű': 'u',
  'ý': 'y', 'ÿ': 'y', 'ž': 'z', 'ź': 'z', 'ż': 'z',
  'ğ': 'g', 'ř': 'r', 'ł': 'l', 'đ': 'd', 'þ': 'p',
};

/// [text] in lower case with the accents above taken off, one character for one, so indices still line up.
String fold(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    out.write(_plain[ch] ?? ch);
  }
  return out.toString();
}

/// Where [query] sits in [text], in [text]'s own indices: every occurrence, for the highlight.
List<(int, int)> matchRanges(String text, String query) {
  final q = fold(query.trim());
  if (q.isEmpty) return const [];
  final folded = fold(text);
  final out = <(int, int)>[];
  for (var i = folded.indexOf(q); i >= 0; i = folded.indexOf(q, i + q.length)) {
    out.add((i, i + q.length));
  }
  return out;
}

bool matchesText(String text, String query) => matchRanges(text, query).isNotEmpty;

/// One line of result: the item's title, what sits under it, and when it happened (newest first within its group).
class SearchHit extends Equatable {
  const SearchHit({
    required this.kind,
    required this.title,
    this.subtitle = '',
    required this.at,
    this.conversationId,
    this.eventId,
    this.list,
    this.path = const [],
    this.noteId,
  });

  final SearchKind kind;
  final String title;
  final String subtitle;
  final DateTime at;

  /// The conversation to open.
  final String? conversationId;

  /// The agenda event; [at] is the day its page opens on.
  final String? eventId;

  /// The to-do list and the task's path inside it (task text, then subtask text).
  final String? list;
  final List<String> path;

  /// The note to edit.
  final String? noteId;

  @override
  List<Object?> get props => [kind, title, subtitle, at, conversationId, eventId, list, path, noteId];
}

/// One kind's results, in the order the page shows them.
class SearchGroup extends Equatable {
  const SearchGroup(this.kind, this.hits);
  final SearchKind kind;
  final List<SearchHit> hits;

  @override
  List<Object?> get props => [kind, hits];
}

/// The groups [query] finds, most recently used first inside each; empty for an empty query. [sessions] is empty until
/// the conversations have loaded, so its group comes last and nothing above it moves when it arrives.
List<SearchGroup> searchAll(
  String query, {
  List<SessionSummary> sessions = const [],
  AgendaEvents events = const {},
  TodoLists todoLists = const {},
  Memos memos = const {},
  FinData? finance,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final groups = <SearchGroup>[];

  void add(SearchKind kind, List<SearchHit> hits) {
    if (hits.isEmpty) return;
    groups.add(SearchGroup(kind, hits..sort((a, b) => b.at.compareTo(a.at))));
  }

  add(SearchKind.agenda, [
    for (final e in events.values)
      if (matchesText('${e.title} ${e.location} ${e.desc}', q))
        SearchHit(
          kind: SearchKind.agenda,
          title: e.title,
          subtitle: e.location.isNotEmpty ? e.location : _firstLine(e.desc),
          at: e.start,
          eventId: e.id,
        ),
  ]);

  final todos = <SearchHit>[];
  for (final MapEntry(key: list, value: items) in todoLists.entries) {
    void walk(List<TodoItem> list_, List<String> path) {
      for (final item in list_) {
        final here = [...path, item.text];
        if (matchesText('${item.text} ${item.desc} ${item.tags.join(' ')}', q)) {
          todos.add(
            SearchHit(
              kind: SearchKind.todo,
              title: item.text,
              subtitle: [if (list != inboxList) list, ?_due(item)].join(' · '),
              at: item.due ?? DateTime.fromMillisecondsSinceEpoch(0),
              list: list,
              path: here,
            ),
          );
        }
        walk(item.children, here);
      }
    }

    walk(items, const []);
  }
  add(SearchKind.todo, todos);

  add(SearchKind.note, [
    for (final MapEntry(key: id, value: m) in memos.entries)
      if (!m.folder && matchesText('${m.title} ${m.body}', q))
        SearchHit(
          kind: SearchKind.note,
          title: m.heading,
          subtitle: _firstLine(m.preview),
          at: DateTime.fromMillisecondsSinceEpoch(m.updated * 1000),
          noteId: id,
        ),
  ]);

  final money = finance;
  if (money != null) {
    add(SearchKind.finance, [
      for (final t in money.txns.values)
        if (matchesText([t.merchant, t.note, t.cat, for (final i in t.items) i.name].whereType<String>().join(' '), q))
          SearchHit(
            kind: SearchKind.finance,
            title: txnTitle(t),
            subtitle: '${t.cat} · ${rupiah(t.amount)}',
            at: t.day,
          ),
      for (final d in money.debts.values)
        if (matchesText('${d.who} ${d.note ?? ''}', q))
          SearchHit(
            kind: SearchKind.finance,
            title: d.who,
            subtitle: [d.note ?? '', rupiah(d.left)].where((s) => s.isNotEmpty).join(' · '),
            at: DateTime.tryParse(d.due ?? '') ?? DateTime.tryParse(d.at) ?? DateTime.fromMillisecondsSinceEpoch(0),
          ),
    ]);
  }

  add(SearchKind.conversation, [
    for (final s in sessions)
      if (matchesText('${s.title} ${s.searchText}', q))
        SearchHit(
          kind: SearchKind.conversation,
          title: s.title,
          at: DateTime.fromMillisecondsSinceEpoch(s.updated * 1000),
          conversationId: s.id,
        ),
  ]);

  return groups;
}

String _firstLine(String text) => text.split('\n').first.trim();

String? _due(TodoItem item) => item.due == null ? null : item.dueLabel;
