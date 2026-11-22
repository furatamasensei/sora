import 'package:equatable/equatable.dart';

import 'note_markdown.dart';

/// One free-text note. On the server: `{title?, body, pinned?, updated}` (`updated` in Unix seconds).
class Memo extends Equatable {
  const Memo({this.title = '', this.body = '', this.pinned = false, this.updated = 0});
  final String title;
  final String body;
  final bool pinned;
  final int updated;

  factory Memo.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Memo(
      title: '${m['title'] ?? ''}',
      body: '${m['body'] ?? ''}',
      pinned: m['pinned'] == true,
      updated: (m['updated'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object> toJson() => {if (title.isNotEmpty) 'title': title, 'body': body, if (pinned) 'pinned': true, 'updated': updated};

  /// The body's text lines (images are shown apart).
  List<String> get _text => [for (final l in body.split('\n')) if (!isImageLine(l)) l];

  /// The title, else the body's first line.
  String get heading => title.isNotEmpty ? title : (_text.firstOrNull ?? '');

  /// What shows under the heading.
  String get preview => (title.isNotEmpty ? _text : _text.skip(1)).join('\n');

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  Memo copyWith({String? title, String? body, bool? pinned, int? updated}) =>
      Memo(title: title ?? this.title, body: body ?? this.body, pinned: pinned ?? this.pinned, updated: updated ?? this.updated);

  @override
  List<Object?> get props => [title, body, pinned, updated];
}

typedef Memos = Map<String, Memo>;
