import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../app/theme_cubit.dart';

/// Light/dark switch with the theme's icon (sun or moon) in its thumb.
class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: dark ? 'Mode gelap' : 'Mode terang',
      child: Switch(
        value: dark,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbIcon: WidgetStatePropertyAll(Icon(dark ? TablerIcons.moon : TablerIcons.sun)),
        onChanged: (on) => context.read<ThemeCubit>().set(on ? ThemeMode.dark : ThemeMode.light),
      ),
    );
  }
}
