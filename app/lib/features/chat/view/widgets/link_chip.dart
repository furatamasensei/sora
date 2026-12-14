// A link the owner pasted, drawn inside their bubble as a chip: the app's icon, the file's title (a Google file's
// own name, read with their grant; any other site's name), and an arrow; a tap opens it.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../integrations/view/widgets/tool_tile.dart';

final _url = RegExp(r'https?://\S+');

/// The Google app a link opens in (sheets, docs, slides), null for any other site.
String? googleApp(Uri url) {
  if (url.host != 'docs.google.com') return null;
  return switch (url.pathSegments.firstOrNull) {
    'spreadsheets' => 'sheets',
    'document' => 'docs',
    'presentation' => 'slides',
    _ => null,
  };
}

/// [text] with each link in it as a chip; [title] reads a Google file's name.
TextSpan linkedText(String text, TextStyle? style, Future<String?> Function(String url) title) {
  final parts = <InlineSpan>[];
  var at = 0;
  for (final m in _url.allMatches(text)) {
    // a sentence's own punctuation after the link is not part of it
    final raw = m[0]!.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
    final url = Uri.tryParse(raw);
    if (url == null || url.host.isEmpty) continue;
    if (m.start > at) parts.add(TextSpan(text: text.substring(at, m.start)));
    parts.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: LinkChip(url, style: style, title: title)));
    at = m.start + raw.length;
  }
  if (parts.isEmpty) return TextSpan(text: text, style: style);
  if (at < text.length) parts.add(TextSpan(text: text.substring(at)));
  return TextSpan(style: style, children: parts);
}

class LinkChip extends StatelessWidget {
  const LinkChip(this.url, {super.key, this.style, required this.title});
  final Uri url;
  final TextStyle? style;
  final Future<String?> Function(String url) title;

  @override
  Widget build(BuildContext context) {
    final app = googleApp(url);
    final color = style?.color ?? DefaultTextStyle.of(context).style.color;
    final site = url.host.replaceFirst(RegExp(r'^www\.'), '');
    Widget label(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style?.copyWith(
        decoration: TextDecoration.underline,
        decorationStyle: TextDecorationStyle.dotted,
        decorationColor: color,
      ),
    );
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => launchUrl(url, mode: LaunchMode.externalApplication),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (app != null) ToolIcon(id: app, size: 18) else Icon(TablerIcons.world, size: 16, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: app == null
                  ? label(site)
                  : FutureBuilder<String?>(
                      future: title(url.toString()),
                      builder: (context, snap) => label(snap.data ?? site),
                    ),
            ),
            Icon(TablerIcons.arrowUpRight, size: 14, color: color),
          ],
        ),
      ),
    );
  }
}
