// The calendar card under a reply (```events block from the server): the events the turn added, changed or listed,
// the first few at once and the rest behind "see more".
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../integrations/view/tool_texts.dart';
import '../../../integrations/view/widgets/tool_tile.dart';

/// The block's events, oldest first; empty when it is not a list of events.
List<Map<String, dynamic>> parseEvents(String json) {
  try {
    final v = jsonDecode(json);
    final list = v is Map ? v['events'] : null;
    return [for (final e in list is List ? list : const []) if (e is Map && e['title'] is String) e.cast<String, dynamic>()];
  } catch (_) {
    return const [];
  }
}

/// "Sen, 14 Des 2026, 15.30 – 17.00"; a day's event shows its date only; one that ends another day names both days.
String eventWhen(Map<String, dynamic> e, String locale) {
  final start = DateTime.tryParse('${e['start'] ?? ''}');
  if (start == null) return '';
  final end = DateTime.tryParse('${e['end'] ?? ''}');
  final day = DateFormat('EEE, d MMM y', locale);
  final time = DateFormat.Hm(locale);
  if (e['all_day'] == true) {
    // an all-day end is the next day, exclusive
    final last = end?.subtract(const Duration(days: 1));
    return last == null || !last.isAfter(start) ? day.format(start) : '${day.format(start)} – ${day.format(last)}';
  }
  final from = '${day.format(start)}, ${time.format(start)}';
  if (end == null) return from;
  final sameDay = end.year == start.year && end.month == start.month && end.day == start.day;
  return sameDay ? '$from – ${time.format(end)}' : '$from – ${day.format(end)}, ${time.format(end)}';
}

class EventsCard extends StatefulWidget {
  const EventsCard(this.json, {super.key});

  /// The ```events block's JSON.
  final String json;

  /// Events shown before "see more".
  static const first = 5;

  @override
  State<EventsCard> createState() => _EventsCardState();
}

class _EventsCardState extends State<EventsCard> {
  late final _events = parseEvents(widget.json);
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    if (_events.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final shown = _all ? _events : _events.take(EventsCard.first).toList();
    final rest = _events.length - shown.length;
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const ToolIcon(id: 'calendar', size: 20),
                const SizedBox(width: 8),
                Text(l.toolName('calendar'), style: t.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text('${shown[i]['title']}', style: t.textTheme.bodyLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                    Text(eventWhen(shown[i], locale), style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
            if (rest > 0)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => setState(() => _all = true),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(TablerIcons.chevronDown, size: 16),
                  label: Text(l.chatEventsMore(rest)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
