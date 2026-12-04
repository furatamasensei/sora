import 'package:material_ui/material_ui.dart';

import '../../data/search_index.dart';

/// [text] with every occurrence of [query] in bold primary, so the reason a row matched shows.
class Highlighted extends StatelessWidget {
  const Highlighted(this.text, {super.key, required this.query, this.style, this.maxLines = 1});

  final String text;
  final String query;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final ranges = matchRanges(text, query);
    if (ranges.isEmpty) return Text(text, style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis);
    final strong = (style ?? Theme.of(context).textTheme.bodyMedium)
        ?.copyWith(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary);
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in ranges) {
      if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
      spans.add(TextSpan(text: text.substring(start, end), style: strong));
      at = end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
