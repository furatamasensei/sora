// Sora's replies are light markdown (paragraphs, lists, bold, inline code, links): drawn as rich text, parsed once per
// text change (a streaming reply re-parses only itself). A ```openui block under the text is drawn as UI, and a
// ```plan / ```file / ```events block as its card.
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../openui/openui_view.dart';
import 'widgets/events_card.dart';

/// The reply's text, and its ```openui block (null = none; an unclosed one is still streaming).
(String, String?) splitUi(String t) {
  final i = t.indexOf('```openui');
  if (i < 0) return (t, null);
  final after = t.substring(i + '```openui'.length);
  final j = after.indexOf('```');
  final text = t.substring(0, i) + (j < 0 ? '' : after.substring(j + 3));
  return (text.trim(), j < 0 ? after : after.substring(0, j));
}

/// The reply's text and every block under it. A plan or file block without its closing fence is still arriving:
/// it is left out until it is complete (the UI block keeps its streaming source, as before).
({String text, String? ui, String? plan, String? file, String? events}) splitReply(String t) {
  var text = t;
  String? plan, file, events;
  for (final name in const ['plan', 'file', 'events']) {
    final tag = '```$name';
    final i = text.indexOf(tag);
    if (i < 0) continue;
    final after = text.substring(i + tag.length);
    final j = after.indexOf('```');
    text = j < 0 ? text.substring(0, i) : text.substring(0, i) + after.substring(j + 3);
    if (j < 0) continue;
    final body = after.substring(0, j);
    switch (name) {
      case 'plan':
        plan = body;
      case 'file':
        file = body;
      default:
        events = body;
    }
  }
  final (plain, ui) = splitUi(text);
  // the blocks sit after the prose: the blank lines before them are not part of the text
  return (text: plain.trimRight(), ui: ui, plan: plan, file: file, events: events);
}

class ReplyText extends StatefulWidget {
  const ReplyText(this.text, {super.key, this.style, this.onAction, this.planBuilder, this.fileBuilder, this.cacheImages = true});
  final String text;
  final TextStyle? style;

  /// False in the plugin-free assistant card engine so network images bypass `path_provider`.
  final bool cacheImages;

  /// What the UI block's buttons, chips and forms ask (null = the block is not drawn).
  final OuAction? onAction;

  /// Draws a ```plan block (null = not drawn here).
  final Widget? Function(String json)? planBuilder;

  /// Draws a ```file block (null = not drawn here).
  final Widget? Function(String json)? fileBuilder;

  @override
  State<ReplyText> createState() => _ReplyTextState();
}

class _ReplyTextState extends State<ReplyText> {
  late var _split = splitReply(widget.text);
  late List<md.Node> _nodes = _parse(_split.text);

  // encodeHtml off: drawn as text, so "&" stays "&" (it showed as "&amp;", seen)
  static List<md.Node> _parse(String t) =>
      md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false).parse(t);

  @override
  void didUpdateWidget(ReplyText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      final was = _split.text;
      _split = splitReply(widget.text);
      if (_split.text != was) _nodes = _parse(_split.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final ui = _split.ui;
    final plan = _split.plan;
    final file = _split.file;
    final planCard = plan == null ? null : widget.planBuilder?.call(plan);
    final fileCard = file == null ? null : widget.fileBuilder?.call(file);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12, // a paragraph break reads as one at 1.5 line height
            children: [for (final n in _nodes) _block(context, n, base)],
          ),
        ),
        if (ui != null && widget.onAction != null)
          OpenUiView(
            ui,
            onAction: widget.onAction!,
            cacheImages: widget.cacheImages,
            // no closing fence after the block yet: still arriving
            streaming: !widget.text.substring(widget.text.indexOf('```openui') + 9).contains('```'),
          ),
        if (planCard != null) KeyedSubtree(key: ValueKey('plan-$plan'), child: planCard),
        if (_split.events case final events?) EventsCard(events, key: ValueKey('events-$events')),
        if (fileCard != null) KeyedSubtree(key: ValueKey('file-$file'), child: fileCard),
      ],
    );
  }

  Widget _block(BuildContext context, md.Node n, TextStyle base) {
    if (n is! md.Element) return Text.rich(TextSpan(text: n.textContent, style: base));
    final scheme = Theme.of(context).colorScheme;
    switch (n.tag) {
      case 'ul' || 'ol':
        var i = 0;
        return Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final li in n.children ?? const <md.Node>[])
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 22, child: Text(n.tag == 'ol' ? '${++i}.' : '•', style: base)),
                    Expanded(child: Text.rich(TextSpan(children: _itemSpans(context, li, base)))),
                  ],
                ),
            ],
          ),
        );
      case 'h1' || 'h2' || 'h3' || 'h4':
        return Text.rich(TextSpan(children: _inline(context, n, base.copyWith(fontWeight: FontWeight.w600))));
      case 'pre':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
          child: Text(n.textContent.trimRight(), style: base.copyWith(fontFamily: 'monospace')),
        );
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: scheme.outlineVariant, width: 3)),
          ),
          child: Text.rich(TextSpan(children: _inline(context, n, base))),
        );
      default:
        return Text.rich(TextSpan(children: _inline(context, n, base)));
    }
  }

  /// A list item's inline spans: paragraphs on their own lines, and a bold title ending in a period/colon
  /// set off from its description on the next line.
  List<InlineSpan> _itemSpans(BuildContext context, md.Node li, TextStyle base) {
    if (li is! md.Element) return _inline(context, li, base);
    final spans = <InlineSpan>[];
    var paragraphs = 0;
    void addSequence(List<md.Node> nodes) {
      if (paragraphs++ > 0) spans.add(TextSpan(text: '\n', style: base));
      var start = 0;
      final first = nodes.isNotEmpty ? nodes.first : null;
      if (first is md.Element && first.tag == 'strong') {
        final title = first.textContent.trim();
        final hasDescription = nodes.skip(1).any((x) => x.textContent.trim().isNotEmpty);
        if (hasDescription && (title.endsWith('.') || title.endsWith(':'))) {
          spans.addAll(_inline(context, first, base));
          spans.add(TextSpan(text: '\n', style: base));
          start = 1;
        }
      }
      for (var i = start; i < nodes.length; i++) {
        spans.addAll(_inline(context, nodes[i], base));
      }
    }

    final inline = <md.Node>[];
    for (final c in li.children ?? const <md.Node>[]) {
      if (c is md.Element && c.tag == 'p') {
        // a loose list item: each paragraph is its own line
        if (inline.isNotEmpty) {
          addSequence(inline);
          inline.clear();
        }
        addSequence((c as md.Element).children ?? const <md.Node>[]);
      } else {
        inline.add(c);
      }
    }
    if (inline.isNotEmpty) addSequence(inline);
    return spans;
  }

  List<InlineSpan> _inline(BuildContext context, md.Node n, TextStyle s) {
    if (n is md.Text) return [TextSpan(text: n.text, style: s)];
    if (n is! md.Element) return [TextSpan(text: n.textContent, style: s)];
    final style = switch (n.tag) {
      'strong' => s.copyWith(fontWeight: FontWeight.w700),
      'em' => s.copyWith(fontStyle: FontStyle.italic),
      'code' => s.copyWith(
        fontFamily: 'monospace',
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
      'a' => s.copyWith(color: Theme.of(context).colorScheme.primary, decoration: TextDecoration.underline),
      _ => s,
    };
    if (n.tag == 'br') return [TextSpan(text: '\n', style: s)];
    // a nested list inside a list item: its items on their own lines
    if (n.tag == 'ul' || n.tag == 'ol') {
      return [
        for (final li in n.children ?? const <md.Node>[]) ...[
          TextSpan(text: '\n• ', style: s),
          ..._inline(context, li, s),
        ],
      ];
    }
    final spans = <InlineSpan>[];
    final kids = n.children ?? const <md.Node>[];
    for (var i = 0; i < kids.length; i++) {
      final c = kids[i];
      // paragraphs inside a list item keep their own lines
      if (i > 0 && c is md.Element && c.tag == 'p') spans.add(TextSpan(text: '\n', style: style));
      spans.addAll(_inline(context, c, style));
    }
    return spans;
  }
}
