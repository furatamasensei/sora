import 'package:equatable/equatable.dart';

import 'note_markdown.dart';

/// One free-text note, or a folder. On the server: `{title?, body, pinned?, updated, in?}` or
/// `{folder: true, title, updated, in?}` (`updated` in Unix seconds, `in` the parent folder's id).
class Memo extends Equatable {
  const Memo({this.title = '', this.body = '', this.pinned = false, this.updated = 0, this.folder = false, this.inFolder});
  final String title;
  final String body;
  final bool pinned;
  final int updated;
  final bool folder;

  /// The parent folder's id; null at the top.
  final String? inFolder;

  factory Memo.fromJson(Object? v) {
    final m = v is Map ? v : const {};
    return Memo(
      title: '${m['title'] ?? ''}',
      body: '${m['body'] ?? ''}',
      pinned: m['pinned'] == true,
      updated: (m['updated'] as num?)?.toInt() ?? 0,
      folder: m['folder'] == true,
      inFolder: m['in'] is String ? m['in'] as String : null,
    );
  }

  Map<String, Object> toJson() => {
    if (title.isNotEmpty) 'title': title,
    if (folder) 'folder': true else 'body': body,
    if (pinned) 'pinned': true,
    'updated': updated,
    'in': ?inFolder,
  };

  /// The body's text lines (images are shown apart).
  List<String> get _text => [for (final l in body.split('\n')) if (!isImageLine(l)) l];

  /// The title, else the body's first line.
  String get heading => title.isNotEmpty ? title : (_text.firstOrNull ?? '');

  /// What shows under the heading.
  String get preview => (title.isNotEmpty ? _text : _text.skip(1)).join('\n');

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  Memo copyWith({String? title, String? body, bool? pinned, int? updated, String? Function()? inFolder}) => Memo(
    title: title ?? this.title,
    body: body ?? this.body,
    pinned: pinned ?? this.pinned,
    updated: updated ?? this.updated,
    folder: folder,
    inFolder: inFolder == null ? this.inFolder : inFolder(),
  );

  @override
  List<Object?> get props => [title, body, pinned, updated, folder, inFolder];
}

typedef Memos = Map<String, Memo>;
