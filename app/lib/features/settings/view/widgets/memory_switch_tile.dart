// The "Sora boleh mengingat" switch: on by default; off stops the tool being offered and the facts being injected in
// every new talk (the facts themselves stay until the owner deletes them).
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../memory/data/memory_repository.dart';

class MemorySwitchTile extends StatefulWidget {
  const MemorySwitchTile({super.key, required this.repo});
  final MemoryRepository repo;

  @override
  State<MemorySwitchTile> createState() => _MemorySwitchTileState();
}

class _MemorySwitchTileState extends State<MemorySwitchTile> {
  late bool _on = widget.repo.prefs?.remember ?? true;

  @override
  void initState() {
    super.initState();
    // the sign-in prefetch usually has it; a cold page reads it once rather than showing a wrong switch
    if (widget.repo.prefs == null) {
      widget.repo.fetch().then((_) {
        final p = widget.repo.prefs;
        if (mounted && p != null) setState(() => _on = p.remember);
      });
    }
  }

  Future<void> _toggle(bool on) async {
    setState(() => _on = on);
    if (await widget.repo.savePrefs(remember: on) || !mounted) return;
    setState(() => _on = !on);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.memorySaveFailed)));
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(TablerIcons.bulb),
    title: Text(context.l10n.memoryAllow),
    subtitle: Text(context.l10n.memoryAllowSubtitle),
    value: _on,
    onChanged: _toggle,
  );
}
