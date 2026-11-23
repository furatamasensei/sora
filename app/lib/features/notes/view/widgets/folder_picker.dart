import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../bloc/notes_cubit.dart';

/// The folder tree as a sheet, `Catatan` at the top: `(id,)` for the picked folder (`(null,)` the top), null when
/// dismissed. `moving` (a folder) and everything below it are left out: it cannot go inside itself.
Future<(String?,)?> pickFolder(BuildContext context, NotesState s, {String? moving, String? current}) {
  final rows = <(String?, String, int)>[(null, 'Catatan', 0)];
  void walk(String? parent, int depth) {
    for (final e in s.children(parent)) {
      if (!e.value.folder || e.key == moving) continue;
      rows.add((e.key, e.value.title.isEmpty ? 'Tanpa nama' : e.value.title, depth));
      walk(e.key, depth + 1);
    }
  }

  walk(null, 1);
  return showModalBottomSheet<(String?,)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text('Pindahkan ke…')),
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
