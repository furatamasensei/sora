// The viewer's host: beside the chat on a wide window (one file at a time), its own full-screen page below that.
// The header is shared; the content is a switch on the file's tool, with the sheet viewer the only one so far.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout/window_size.dart';
import '../../l10n/l10n.dart';
import '../integrations/view/widgets/tool_tile.dart';
import 'sheet/sheet_view.dart';
import 'viewer_cubit.dart';

/// The chat with the panel beside it on an expanded window; the chat alone otherwise.
class ViewerHost extends StatefulWidget {
  const ViewerHost({super.key, required this.chat});
  final Widget chat;

  @override
  State<ViewerHost> createState() => _ViewerHostState();
}

class _ViewerHostState extends State<ViewerHost> {
  /// The file the panel is expanded for (null = beside the chat).
  String? _expandedFor;

  @override
  Widget build(BuildContext context) => BlocBuilder<ViewerCubit, ViewerFile?>(
    builder: (context, file) {
      if (file == null || WindowSize.of(context) != WindowSize.expanded) return widget.chat;
      final expanded = _expandedFor == file.id;
      final panel = ViewerPanel(
        file: file,
        expanded: expanded,
        onExpand: () => setState(() => _expandedFor = expanded ? null : file.id),
        onClose: () {
          setState(() => _expandedFor = null);
          context.read<ViewerCubit>().closeFile();
        },
      );
      if (expanded) return panel;
      return Row(
        children: [
          Expanded(child: widget.chat),
          VerticalDivider(width: 1, color: Theme.of(context).dividerColor),
          SizedBox(width: MediaQuery.sizeOf(context).width * 0.45, child: panel),
        ],
      );
    },
  );
}

/// The panel's own page, pushed below an expanded window (back returns to the chat).
class ViewerPage extends StatelessWidget {
  const ViewerPage({super.key, required this.file});
  final ViewerFile? file;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: file == null
          ? const SizedBox.shrink()
          : ViewerPanel(file: file!, onClose: () => Navigator.of(context).maybePop()),
    ),
  );
}

/// The file's title and actions above its viewer.
class ViewerPanel extends StatelessWidget {
  const ViewerPanel({super.key, required this.file, required this.onClose, this.onExpand, this.expanded = false});
  final ViewerFile file;
  final VoidCallback onClose;

  /// Wide windows only; null hides the expand button (the page is already full screen on a phone).
  final VoidCallback? onExpand;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              ToolIcon(id: file.tool, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Text(file.name, style: t.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: l.viewerOpenInSheets,
                icon: const Icon(TablerIcons.externalLink, size: 20),
                onPressed: () => launchUrl(Uri.parse(file.url), mode: LaunchMode.externalApplication),
              ),
              if (onExpand != null)
                IconButton(
                  tooltip: expanded ? l.viewerCollapse : l.viewerExpand,
                  icon: Icon(expanded ? TablerIcons.minimize : TablerIcons.maximize, size: 20),
                  onPressed: onExpand,
                ),
              IconButton(tooltip: l.viewerClose, icon: const Icon(TablerIcons.x, size: 20), onPressed: onClose),
            ],
          ),
        ),
        Divider(height: 1, color: Theme.of(context).dividerColor),
        Expanded(
          child: switch (file.tool) {
            'sheets' => SheetView(file: file),
            _ => const SizedBox.shrink(),
          },
        ),
      ],
    );
  }
}
