// Sora's replies are light markdown (paragraphs, lists, bold, inline code, links): drawn as rich text, parsed once per
// text change (a streaming reply re-parses only itself).
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

class ReplyText extends StatefulWidget {
  const ReplyText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  State<ReplyText> createState() => _ReplyTextState();
}

class _ReplyTextState extends State<ReplyText> {
  late List<md.Node> _nodes = _parse(widget.text);

  // encodeHtml off: drawn as text, so "&" stays "&" (it showed as "&amp;", seen)
  static List<md.Node> _parse(String t) =>
      md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false).parse(t);

  @override
  void didUpdateWidget(ReplyText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _nodes = _parse(widget.text);
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [for (final n in _nodes) _block(context, n, base)],
      ),
    );
  }

  Widget _block(BuildContext context, md.Node n, TextStyle base) {
    if (n is! md.Element) return Text.rich(TextSpan(text: n.textContent, style: base));
    final scheme = Theme.of(context).colorScheme;
    switch (n.tag) {
      case 'ul' || 'ol':
        var i = 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            for (final li in n.children ?? const <md.Node>[])
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 22, child: Text(n.tag == 'ol' ? '${++i}.' : '•', style: base)),
                  Expanded(child: Text.rich(TextSpan(children: _inline(context, li, base)))),
                ],
              ),
          ],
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
    return [for (final c in n.children ?? const <md.Node>[]) ..._inline(context, c, style)];
  }
}
