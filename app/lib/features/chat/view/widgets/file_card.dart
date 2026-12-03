// The file card under a reply that changed a file: the summary and a row that opens the viewer panel on that file
// and tab (specs/012 US4). A card that arrives live opens the panel once on its own; a restored chat only on tap.
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../integrations/view/tool_texts.dart';
import '../../../integrations/view/widgets/tool_tile.dart';
import '../../../viewer/viewer_cubit.dart';

class FileCard extends StatefulWidget {
  const FileCard(this.json, {super.key, required this.onOpen, this.live = false});

  /// The ```file block's JSON.
  final String json;
  final void Function(ViewerFile file) onOpen;

  /// The reply just finished in this session (not a restored conversation): the panel opens once by itself.
  final bool live;

  @override
  State<FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<FileCard> {
  ViewerFile? _file;
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    _file = _parse(widget.json);
    if (!widget.live || _file == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _opened) return;
      _opened = true;
      widget.onOpen(_file!);
    });
  }

  static ViewerFile? _parse(String json) {
    try {
      final v = jsonDecode(json);
      return v is Map ? ViewerFile.fromJson(v.cast<String, dynamic>()) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    if (f == null) return const SizedBox.shrink();
    final t = Theme.of(context);
    final l = context.l10n;
    final summary = [for (final s in _summary(widget.json)) s];
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            for (final line in summary) Text(line, style: t.textTheme.bodyMedium),
            InkWell(
              onTap: () => widget.onOpen(f),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    ToolIcon(id: f.tool, size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(f.name, style: t.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(
                            f.tab ?? l.toolName(f.tool),
                            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(TablerIcons.chevronRight, size: 18, color: t.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<String> _summary(String json) {
    try {
      final v = jsonDecode(json);
      final s = v is Map ? v['summary'] : null;
      return [
        if (s is List)
          for (final line in s) '$line',
      ];
    } catch (_) {
      return const [];
    }
  }
}
