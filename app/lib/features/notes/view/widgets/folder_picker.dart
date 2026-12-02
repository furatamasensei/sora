import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/tag_chip.dart' show tagColor, tagPalette;
import '../../bloc/notes_cubit.dart';

/// The folder tree as a sheet, `Catatan` at the top: `(id,)` for the picked folder (`(null,)` the top), null when
/// dismissed. `moving` (a folder) and everything below it are left out: it cannot go inside itself.
Future<(String?,)?> pickFolder(BuildContext context, NotesState s, {String? moving, String? current}) {
  final rows = <(String?, String, int)>[(null, context.l10n.notesTitle, 0)];
  void walk(String? parent, int depth) {
    for (final e in s.children(parent)) {
      if (!e.value.folder || e.key == moving) continue;
      rows.add((e.key, e.value.title.isEmpty ? context.l10n.notesUntitled : e.value.title, depth));
      walk(e.key, depth + 1);
    }
  }

  walk(null, 1);
  return showAdaptiveSheet<(String?,)>(
    context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(context.l10n.notesMoveTo)),
          for (final (id, name, depth) in rows)
            ListTile(
              contentPadding: EdgeInsets.only(left: 24.0 + depth * 20, right: 24),
              leading: Icon(id == null ? TablerIcons.notes : TablerIcons.folder),
              title: Text(name),
              trailing: id == current ? const Icon(TablerIcons.check) : null,
              onTap: () => Navigator.pop(ctx, (id,)),
            ),
        ],
      ),
    ),
  );
}

/// A folder colour from the tag palette, or `Bawaan` (none): `(hex,)` / `(null,)`, null when dismissed.
Future<(String?,)?> pickColor(BuildContext context, String? current) {
  final scheme = Theme.of(context).colorScheme;
  Widget swatch(BuildContext ctx, String? hex, String label) => Semantics(
    label: label,
    button: true,
    selected: hex == current,
    child: InkResponse(
      onTap: () => Navigator.pop(ctx, (hex,)),
      radius: 28,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: hex == null ? scheme.surfaceContainerHighest : tagColor(hex),
          shape: BoxShape.circle,
          border: Border.all(color: hex == current ? scheme.onSurface : Colors.transparent, width: 3),
        ),
        child: hex == null ? Icon(TablerIcons.ban, color: scheme.onSurfaceVariant) : null,
      ),
    ),
  );
  return showAdaptiveSheet<(String?,)>(
    context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(context.l10n.notesFolderColor)),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                swatch(ctx, null, context.l10n.notesColorDefault),
                for (final (i, hex) in tagPalette.indexed)
                  swatch(ctx, hex, context.l10n.notesColorNumber(i + 1)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
