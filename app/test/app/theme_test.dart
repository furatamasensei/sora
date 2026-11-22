import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yui_companion/app/theme.dart';

void main() {
  test('dividers are the tree-line colour: half the outline over the page, opaque', () {
    for (final t in [lightTheme, darkTheme]) {
      final line = Color.alphaBlend(t.colorScheme.outlineVariant.withValues(alpha: 0.5), t.scaffoldBackgroundColor);
      expect(t.dividerTheme.color, line);
      expect(t.dividerColor, line);
    }
  });
}
