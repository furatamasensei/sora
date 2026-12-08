import 'package:flutter/painting.dart';
import 'package:flutter_quill/flutter_quill.dart' show BlockEmbed;
import 'package:flutter_quill/quill_delta.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_quill/markdown_quill.dart';

/// A note's body is markdown on the server (Sora writes it too); the editor works on a Quill [Delta].
///
/// Line by line, not as a markdown document: one Enter is one line and blank lines stay, as notes were always
/// written. Each line's prefix (`# `, `- `, `1. `, `- [ ] `, `> `) is its block style; the rest is inline markdown.
final _inlineToDelta = MarkdownToDelta(markdownDocument: md.Document(encodeHtml: false, extensionSet: md.ExtensionSet.gitHubFlavored));
// escapes only what would turn into formatting, so the raw text Sora reads stays clean (no `\.` or `\<`)
final _inlineToMarkdown = DeltaToMarkdown(
  customContentHandler: (text, out) => out.write(text.value.replaceAllMapped(RegExp(r'[\\*`~\[\]]'), (m) => '\\${m[0]}')),
);

const _prefixes = <(String, Map<String, dynamic>)>[
  ('### ', {'header': 3}),
  ('## ', {'header': 2}),
  ('# ', {'header': 1}),
  ('- [ ] ', {'list': 'unchecked'}),
  ('- [x] ', {'list': 'checked'}),
  ('- ', {'list': 'bullet'}),
  ('* ', {'list': 'bullet'}),
  ('> ', {'blockquote': true}),
];
final _ordered = RegExp(r'^\d+\. ');

/// An image in a note: a line of its own, `![name](<src>)`. `att:<id>` is a file stored by `/attachments`;
/// `local:<key>` one still uploading from this phone (its bytes are in memory), replaced by its `att:` when done.
final _image = RegExp(r'^!\[[^\]]*\]\(((?:att|local):[A-Za-z0-9_-]+)\)$', multiLine: true);

/// The srcs of a note's images, in order.
List<String> noteImages(String body) => [for (final m in _image.allMatches(body)) m[1]!];

/// Where the image `src` sits in the editor's document, if it is still there.
int? imageOffset(Delta doc, String src) {
  var at = 0;
  for (final op in doc.toList()) {
    final d = op.data;
    if (d is Map && d[BlockEmbed.imageType] == src) return at;
    at += op.length!;
  }
  return null;
}

/// Whether a body line is an image (not text).
bool isImageLine(String line) => _image.hasMatch(line.trim());

Delta markdownToDelta(String body) {
  final delta = Delta();
  for (final line in body.split('\n')) {
    final image = _image.firstMatch(line.trim());
    if (image != null) {
      delta
        ..insert({BlockEmbed.imageType: image[1]!})
        ..insert('\n');
      continue;
    }
    var content = line;
    Map<String, dynamic>? attrs;
    final number = _ordered.firstMatch(line);
    if (number != null) {
      (content, attrs) = (line.substring(number.end), {'list': 'ordered'});
    } else {
      for (final (p, a) in _prefixes) {
        if (line.startsWith(p)) {
          (content, attrs) = (line.substring(p.length), a);
          break;
        }
      }
    }
    if (content.trim().isNotEmpty) {
      // a one-line paragraph: its text runs, then its own newline (dropped; the line's style is set below)
      for (final op in _inlineToDelta.convert(content).toList()) {
        final text = (op.data as String).replaceAll('\n', '');
        if (text.isNotEmpty) delta.insert(text, op.attributes);
      }
    }
    delta.insert('\n', attrs);
  }
  return delta;
}

/// The delta's lines: each one's text runs and its block style (on its newline). An image is always a line of its
/// own, even with text beside it on the editor's line.
List<(Delta, Map<String, dynamic>?)> _lines(Delta delta) {
  final lines = <(Delta, Map<String, dynamic>?)>[];
  var line = Delta();
  var afterImage = false; // the image's own newline, when it follows at once, ends nothing more
  for (final op in delta.toList()) {
    final data = op.data;
    if (data is! String) {
      if (line.isNotEmpty) lines.add((line, null));
      lines.add((Delta()..insert(data, op.attributes), null));
      line = Delta();
      afterImage = true;
      continue;
    }
    final parts = data.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) {
        line.insert(parts[i], op.attributes);
        afterImage = false;
      }
      if (i < parts.length - 1) {
        if (!(afterImage && line.isEmpty)) {
          lines.add((line, op.attributes));
          line = Delta();
        }
        afterImage = false;
      }
    }
  }
  if (line.isNotEmpty) lines.add((line, null));
  return lines;
}

String deltaToMarkdown(Delta delta) {
  var number = 0;
  final out = [
    for (final (line, attrs) in _lines(delta))
      () {
        final image = _imageOf(line);
        if (image != null) return '![]($image)';
        number = attrs?['list'] == 'ordered' ? number + 1 : 0;
        final text = line.isEmpty ? '' : _inlineToMarkdown.convert(line..insert('\n')).trimRight();
        return '${_prefix(attrs, number, markdown: true)}$text';
      }(),
  ];
  return out.join('\n').trimRight();
}

/// The image a line holds (its src), if it is one.
String? _imageOf(Delta line) {
  for (final op in line.toList()) {
    final d = op.data;
    if (d is Map && d[BlockEmbed.imageType] is String) return d[BlockEmbed.imageType] as String;
  }
  return null;
}

String _prefix(Map<String, dynamic>? attrs, int number, {required bool markdown}) => switch (attrs) {
  {'header': final int h} => markdown ? '${'#' * h} ' : '',
  {'list': 'ordered'} => '$number. ',
  {'list': 'bullet'} => markdown ? '- ' : '• ',
  {'list': 'unchecked'} => markdown ? '- [ ] ' : '☐ ',
  {'list': 'checked'} => markdown ? '- [x] ' : '☑ ',
  {'blockquote': true} => markdown ? '> ' : '',
  _ => '',
};

final _plainCache = <String, String>{};
final _spanCache = <(String, int), TextSpan>{};
const _maxMarkdownCache = 256;

/// The markdown as plain text, without its marks (a card's heading).
String markdownToPlain(String body) {
  final hit = _plainCache[body];
  if (hit != null) return hit;
  final out = [
    for (final (line, _) in _lines(markdownToDelta(body)))
      if (_imageOf(line) == null) line.toList().map((o) => o.data).join(),
  ].join('\n');
  if (_plainCache.length >= _maxMarkdownCache) _plainCache.clear();
  return _plainCache[body] = out;
}

/// The markdown as it looks in the editor, for a card's preview: headings bold, lists with their bullet or box,
/// bold, italic, strikethrough, code and links.
TextSpan markdownToSpan(String body, {required Color link}) {
  final key = (body, link.toARGB32());
  final hit = _spanCache[key];
  if (hit != null) return hit;
  var number = 0;
  final lines = [for (final l in _lines(markdownToDelta(body))) if (_imageOf(l.$1) == null) l];
  final span = TextSpan(
    children: [
      for (final (i, (line, attrs)) in lines.indexed) ...[
        if (i > 0) const TextSpan(text: '\n'),
        () {
          number = attrs?['list'] == 'ordered' ? number + 1 : 0;
          return TextSpan(text: _prefix(attrs, number, markdown: false));
        }(),
        for (final op in line.toList())
          TextSpan(
            text: op.data as String,
            style: TextStyle(
              fontWeight: op.attributes?['bold'] == true || attrs?['header'] != null ? FontWeight.w700 : null,
              fontStyle: op.attributes?['italic'] == true || attrs?['blockquote'] == true ? FontStyle.italic : null,
              decoration: op.attributes?['strike'] == true || attrs?['list'] == 'checked'
                  ? TextDecoration.lineThrough
                  : op.attributes?['link'] != null
                  ? TextDecoration.underline
                  : null,
              fontFamily: op.attributes?['code'] == true ? 'monospace' : null,
              color: op.attributes?['link'] != null ? link : null,
            ),
          ),
      ],
    ],
  );
  if (_spanCache.length >= _maxMarkdownCache) _spanCache.clear();
  return _spanCache[key] = span;
}
