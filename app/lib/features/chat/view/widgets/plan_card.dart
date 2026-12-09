// The plan card under a reply: what Sora proposes to change, and Batal / Konfirmasi (specs/012 US2). Its state comes
// from the conversation (never stored): waiting until the owner's next turn, then confirmed, cancelled or expired.
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../l10n/l10n.dart';
import '../../../integrations/view/tool_texts.dart';
import '../../../integrations/view/widgets/connector_tile.dart' show connectorLogo;
import '../../../integrations/view/widgets/tool_tile.dart';
import '../../../todo/view/widgets/info_chip.dart';

enum PlanState { waiting, confirmed, cancelled, expired }

/// The plan's state from the owner's first turn after it (null = none yet).
PlanState planState(String id, String? nextUser) {
  if (nextUser == null) return PlanState.waiting;
  final marker = '[[plan:$id:';
  if (!nextUser.startsWith(marker)) return PlanState.expired;
  return nextUser.startsWith('${marker}ok]]') ? PlanState.confirmed : PlanState.cancelled;
}

class PlanCard extends StatefulWidget {
  const PlanCard(this.json, {super.key, required this.nextUser, required this.onAnswer});

  /// The ```plan block's JSON.
  final String json;

  /// The first user turn after the card (null = none yet).
  final String? nextUser;

  /// The owner's answer as the chat message `[[plan:<id>:ok]]` / `...:no]]`; the card sends it once.
  final void Function(String message) onAnswer;

  @override
  State<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<PlanCard> {
  Map<String, dynamic>? _plan;
  bool _answered = false;

  @override
  void initState() {
    super.initState();
    _plan = _parse(widget.json);
  }

  static Map<String, dynamic>? _parse(String json) {
    try {
      final v = jsonDecode(json);
      return v is Map ? v.cast<String, dynamic>() : null;
    } catch (_) {
      return null; // not a plan: draw nothing
    }
  }

  void _answer(String id, bool ok) {
    if (_answered) return;
    setState(() => _answered = true);
    widget.onAnswer('[[plan:$id:${ok ? 'ok' : 'no'}]]');
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    if (p == null) return const SizedBox.shrink();
    final l = context.l10n;
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final id = '${p['id'] ?? ''}';
    final tool = '${p['tool'] ?? ''}';
    // A connected app (specs/029): the server also sends its display name, e.g. "Linear"; Google plans send none.
    final app = p['app'] is String && (p['app'] as String).isNotEmpty ? p['app'] as String : null;
    final kind = '${p['kind'] ?? ''}';
    final file = p['file'];
    final fileName = file is Map ? file['name'] as String? : null;
    final url = file is Map ? file['url'] as String? : null;
    final steps = [for (final s in p['steps'] as List? ?? const []) '$s'];
    final state = planState(id, widget.nextUser);
    final muted = t.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                googleTools.contains(tool) ? ToolIcon(id: tool, size: 36) : _ConnectorIcon(size: 36, logo: connectorLogo(tool)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(kind, style: t.textTheme.titleSmall),
                      Text(app ?? (googleTools.contains(tool) ? l.toolName(tool) : _named(tool)), style: muted),
                    ],
                  ),
                ),
              ],
            ),
            if (fileName != null)
              InkWell(
                onTap: url == null ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(TablerIcons.link, size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodyMedium?.copyWith(
                            color: scheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (steps.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  for (var i = 0; i < steps.length; i++)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 22, child: Text('${i + 1}.', style: muted)),
                        Expanded(child: Text(steps[i], style: t.textTheme.bodyMedium)),
                      ],
                    ),
                ],
              ),
            if (state == PlanState.waiting)
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  OutlinedButton(onPressed: _answered ? null : () => _answer(id, false), child: Text(l.planCancel)),
                  FilledButton(onPressed: _answered ? null : () => _answer(id, true), child: Text(l.planConfirm)),
                ],
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: switch (state) {
                  PlanState.confirmed => InfoChip(
                    icon: TablerIcons.circleCheck,
                    text: l.planConfirmed,
                    color: scheme.primary,
                  ),
                  PlanState.cancelled => InfoChip(icon: TablerIcons.x, text: l.planCancelled),
                  PlanState.expired => InfoChip(icon: TablerIcons.clock, text: l.planExpired),
                  PlanState.waiting => const SizedBox.shrink(),
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The Google tools a plan can name; any other id is a connected app (specs/029).
const googleTools = {'calendar', 'sheets', 'docs', 'drive', 'gmail', 'forms', 'slides'};

/// A connected app's name when the plan carries none: its id, capitalised ("notion" → "Notion").
String _named(String id) => id.isEmpty ? id : id[0].toUpperCase() + id.substring(1);

/// A connected app's logo as the plugins page draws it (rounded app icon), else that page's soft tile and a plug.
class _ConnectorIcon extends StatelessWidget {
  const _ConnectorIcon({required this.size, this.logo});
  final double size;
  final String? logo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final logo = this.logo;
    if (logo != null) {
      return SizedBox.square(
        dimension: size,
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.18),
            child: Image.asset(
              logo,
              width: size * 0.8,
              height: size * 0.8,
              cacheWidth: (size * 0.8 * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0)).round().clamp(32, 512),
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: Container(
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
        child: Icon(TablerIcons.plug, size: size * 0.5, color: scheme.onSurfaceVariant),
      ),
    );
  }
}
