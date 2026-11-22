import 'package:flutter/painting.dart';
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

Delta markdownToDelta(String body) {
  final delta = Delta();
  for (final line in body.split('\n')) {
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

/// The delta's lines: each one's text runs and its block style (on its newline).
List<(Delta, Map<String, dynamic>?)> _lines(Delta delta) {
  final lines = <(Delta, Map<String, dynamic>?)>[];
  var line = Delta();
  for (final op in delta.toList()) {
    final data = op.data;
    if (data is! String) continue; // no embeds in notes
    final parts = data.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) line.insert(parts[i], op.attributes);
      if (i < parts.length - 1) {
        lines.add((line, op.attributes));
        line = Delta();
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
        number = attrs?['list'] == 'ordered' ? number + 1 : 0;
        final text = line.isEmpty ? '' : _inlineToMarkdown.convert(line..insert('\n')).trimRight();
        return '${_prefix(attrs, number, markdown: true)}$text';
      }(),
  ];
  return out.join('\n').trimRight();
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

/// The markdown as plain text, without its marks (a card's heading).
String markdownToPlain(String body) =>
    [for (final (line, _) in _lines(markdownToDelta(body))) line.toList().map((o) => o.data).join()].join('\n');

/// The markdown as it looks in the editor, for a card's preview: headings bold, lists with their bullet or box,
/// bold, italic, strikethrough, code and links.
TextSpan markdownToSpan(String body, {required Color link}) {
  var number = 0;
  final lines = _lines(markdownToDelta(body));
  return TextSpan(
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
}
