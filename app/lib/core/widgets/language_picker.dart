import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../app/locale_cubit.dart';
import '../../l10n/l10n.dart';
import '../layout/adaptive_sheet.dart';

/// Opens the app language picker sheet; returns true if the user selected an option.
Future<bool> showLanguagePicker(BuildContext context) async {
  final picked = context.read<LocaleCubit>().state;
  final now = appLanguages[Localizations.localeOf(context).languageCode] ?? appLanguages['en']!;
  final changed = await showAdaptiveSheet<bool>(
    context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(sheet.l10n.languageTitle, style: Theme.of(sheet).textTheme.titleMedium),
          ),
          _LanguageOption(
            label: sheet.l10n.languageDevice,
            subtitle: sheet.l10n.languageDeviceSubtitle(now),
            selected: picked == null,
            onTap: () => _pick(sheet, null),
          ),
          for (final MapEntry(key: code, value: name) in appLanguages.entries)
            _LanguageOption(
              label: name,
              selected: picked?.languageCode == code,
              onTap: () => _pick(sheet, code),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  return changed == true;
}

void _pick(BuildContext sheet, String? code) {
  sheet.read<LocaleCubit>().set(code);
  Navigator.of(sheet).pop(true);
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({required this.label, this.subtitle, required this.selected, required this.onTap});
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: selected ? Icon(TablerIcons.check, color: Theme.of(context).colorScheme.primary) : null,
    selected: selected,
    onTap: onTap,
  );
}
