import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/theme_cubit.dart';

void main() {
  test('a theme is saved and read back by the next launch', () {
    String? saved;
    ThemeCubit(read: () => saved, write: (name) => saved = name).set(ThemeMode.dark);
    expect(saved, 'dark');
    expect(ThemeCubit(read: () => saved).state, ThemeMode.dark);
  });

  test('nothing saved (or a broken value) means the system theme', () {
    expect(ThemeCubit(read: () => null).state, ThemeMode.system);
    expect(ThemeCubit(read: () => 'purple').state, ThemeMode.system);
  });
}