import 'package:equatable/equatable.dart';

/// One to-do item. On the server: plain text when it is only text (what older builds read), else
/// `{"text", "done"?, "due"?, "tags"?, "by"?}` with `due` as local `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM`, the same as Sora
/// writes; `tags` are names from the account's `todo_tags` colours; `by` is absent when the account's owner made it and
/// `"sora"` when the assistant did; `att` lists its attachments ([TodoAttachment]).
class TodoItem extends Equatable {
  const TodoItem(
    this.text, {
    this.done = false,
    this.due,
    this.dueHasTime = true,
    this.tags = const [],
    this.by,
    this.children = const [],
    this.attachments = const [],
    this.desc = '',
    this.gcalId,
    this.gcalHash,
  });
  final String text;
  final bool done;
  final DateTime? due;
  final bool dueHasTime;
  final List<String> tags;

  /// `null` for the account's owner, `sora` for the assistant.
  final String? by;

  /// One level of subtasks.
  final List<TodoItem> children;

  /// Files on the Sorarin server and links (`att`).
  final List<TodoAttachment> attachments;

  /// The optional description written on the task's page (`desc`); empty when none.
  final String desc;

  /// Linked Google Calendar event id (`gcal_id`); null when unsynced.
  final String? gcalId;

  /// Canonical sync hash (`gcal_hash`); null when unsynced.
  final String? gcalHash;

  factory TodoItem.fromJson(Object? v) {
    if (v is Map) {
      final d = '${v['due'] ?? ''}';
      return TodoItem(
        '${v['text'] ?? ''}',
        done: v['done'] == true,
        due: DateTime.tryParse(d),
        dueHasTime: d.contains('T'),
        tags: v['tags'] is List ? [for (final t in v['tags'] as List) '$t'] : const [],
        by: v['by'] is String ? v['by'] as String : null,
        children: v['sub'] is List ? [for (final c in v['sub'] as List) TodoItem.fromJson(c)] : const [],
        attachments: v['att'] is List ? [for (final a in v['att'] as List) if (a is Map) TodoAttachment.fromJson(a)] : const [],
        desc: v['desc'] is String ? v['desc'] as String : '',
        gcalId: v['gcal_id'] is String ? v['gcal_id'] as String : null,
        gcalHash: v['gcal_hash'] is String ? v['gcal_hash'] as String : null,
      );
    }
    return TodoItem('$v');
  }

  Object toJson() {
    if (!done &&
        due == null &&
        tags.isEmpty &&
        by == null &&
        children.isEmpty &&
        attachments.isEmpty &&
        desc.isEmpty &&
        gcalId == null &&
        gcalHash == null) {
      return text;
    }
    return {
      'text': text,
      if (done) 'done': true,
      if (due != null) 'due': dueText,
      if (tags.isNotEmpty) 'tags': tags,
      if (by != null) 'by': by,
      if (children.isNotEmpty) 'sub': [for (final c in children) c.toJson()],
      if (attachments.isNotEmpty) 'att': [for (final a in attachments) a.toJson()],
      if (desc.isNotEmpty) 'desc': desc,
      if (gcalId != null) 'gcal_id': gcalId,
      if (gcalHash != null) 'gcal_hash': gcalHash,
    };
  }

  String get dueText {
    final d = due!;
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${d.year}-${two(d.month)}-${two(d.day)}';
    return dueHasTime ? '${date}T${two(d.hour)}:${two(d.minute)}' : date;
  }

  /// `dd/mm/yyyy[ hh:mm]` under the item.
  String get dueLabel {
    final d = due!;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}${dueHasTime ? ' ${two(d.hour)}:${two(d.minute)}' : ''}';
  }

  TodoItem copyWith({
    String? text,
    bool? done,
    DateTime? Function()? due,
    bool? dueHasTime,
    List<String>? tags,
    String? by,
    List<TodoItem>? children,
    List<TodoAttachment>? attachments,
    String? desc,
    String? gcalId,
    String? gcalHash,
  }) => TodoItem(
    text ?? this.text,
    done: done ?? this.done,
    due: due != null ? due() : this.due,
    dueHasTime: dueHasTime ?? this.dueHasTime,
    tags: tags ?? this.tags,
    by: by ?? this.by,
    children: children ?? this.children,
    attachments: attachments ?? this.attachments,
    desc: desc ?? this.desc,
    gcalId: gcalId ?? this.gcalId,
    gcalHash: gcalHash ?? this.gcalHash,
  );

  @override
  List<Object?> get props => [text, done, due, dueHasTime, tags, by, children, attachments, desc, gcalId, gcalHash];
}

/// A task's attachment: a file kept on the Sorarin server (`id`, `mime`) or a link (`url`). Sora reads both.
class TodoAttachment extends Equatable {
  const TodoAttachment({this.id, this.url, required this.name, this.mime});
  final String? id, url, mime;
  final String name;

  bool get isLink => url != null;

  factory TodoAttachment.fromJson(Map v) => TodoAttachment(
    id: v['id'] as String?,
    url: v['url'] as String?,
    name: '${v['name'] ?? ''}',
    mime: v['mime'] as String?,
  );

  Map<String, Object> toJson() => isLink ? {'url': url!, 'name': name} : {'id': id!, 'name': name, 'mime': mime ?? ''};

  @override
  List<Object?> get props => [id, url, name, mime];
}

/// The task at `path` (task text, then subtask text), or null when it is not there (any more).
TodoItem? itemAt(List<TodoItem> items, List<String> path) {
  if (path.isEmpty) return null;
  for (final i in items) {
    if (i.text == path.first) return path.length == 1 ? i : itemAt(i.children, path.sublist(1));
  }
  return null;
}

/// The http(s) links written in a text (a task's description), in order, each once; punctuation that ends a
/// sentence or closes a bracket is not part of a link.
List<Uri> linksIn(String text) {
  final out = <Uri>[];
  for (final m in RegExp(r'https?://[^\s<>"]+', caseSensitive: false).allMatches(text)) {
    final raw = m.group(0)!.replaceFirst(RegExp(r'[.,;:!?)\]}]+$'), '');
    final u = Uri.tryParse(raw);
    if (u != null && u.host.isNotEmpty && !out.contains(u)) out.add(u);
  }
  return out;
}

typedef TodoLists = Map<String, List<TodoItem>>;

/// A parent list's own deadline and tags, kept in the account's settings so it follows every device.
class TodoMeta extends Equatable {
  const TodoMeta({this.due, this.dueHasTime = true, this.tags = const [], this.by, this.desc = '', this.attachments = const []});
  final DateTime? due;
  final bool dueHasTime;
  final List<String> tags;

  /// `null` for the account's owner, `sora` for the assistant.
  final String? by;

  /// The list's own description and attachments, like a task's.
  final String desc;
  final List<TodoAttachment> attachments;

  bool get isEmpty => due == null && tags.isEmpty && by == null && desc.isEmpty && attachments.isEmpty;

  factory TodoMeta.fromJson(Object? v) {
    if (v is! Map) return const TodoMeta();
    final d = '${v['due'] ?? ''}';
    return TodoMeta(
      due: DateTime.tryParse(d),
      dueHasTime: d.contains('T'),
      tags: v['tags'] is List ? [for (final t in v['tags'] as List) '$t'] : const [],
      by: v['by'] is String ? v['by'] as String : null,
      desc: v['desc'] is String ? v['desc'] as String : '',
      attachments: v['att'] is List ? [for (final a in v['att'] as List) if (a is Map) TodoAttachment.fromJson(a)] : const [],
    );
  }

  Map<String, Object> toJson() {
    final d = due;
    String two(int n) => n.toString().padLeft(2, '0');
    return {
      if (d != null) 'due': '${d.year}-${two(d.month)}-${two(d.day)}${dueHasTime ? 'T${two(d.hour)}:${two(d.minute)}' : ''}',
      if (tags.isNotEmpty) 'tags': tags,
      'by': ?by,
      if (desc.isNotEmpty) 'desc': desc,
      if (attachments.isNotEmpty) 'att': [for (final a in attachments) a.toJson()],
    };
  }

  String get dueLabel {
    final d = due!;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}${dueHasTime ? ' ${two(d.hour)}:${two(d.minute)}' : ''}';
  }

  TodoMeta copyWith({DateTime? Function()? due, bool? dueHasTime, List<String>? tags, String? desc, List<TodoAttachment>? attachments}) => TodoMeta(
    due: due != null ? due() : this.due,
    dueHasTime: dueHasTime ?? this.dueHasTime,
    tags: tags ?? this.tags,
    by: by,
    desc: desc ?? this.desc,
    attachments: attachments ?? this.attachments,
  );

  @override
  List<Object?> get props => [due, dueHasTime, tags, by, desc, attachments];
}
