import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/view/widgets/todo_item_tile.dart';

void main() {
  testWidgets('a tap on the ring folds; a tap elsewhere opens the task', (t) async {
    var folds = 0, taps = 0;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: ReorderableListView(
            onReorderItem: (_, _) {},
            children: [
              TodoItemTile(
                key: const ValueKey('t'),
                item: const TodoItem('proyek', children: [TodoItem('a')]),
                index: 0,
                editing: false,
                progress: 0,
                onToggle: () {},
                onTap: () => taps++,
                onFold: () => folds++,
                onEditMode: () {},
                onRename: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    final ring = t.getCenter(find.byType(CircularProgressIndicator));
    await t.tapAt(ring);
    expect((folds, taps), (1, 0));
    // 10 px above the ring's 18 px box is still the ring's target (48 px tall)
    await t.tapAt(ring.translate(0, -18));
    expect((folds, taps), (2, 0));
    await t.tap(find.text('proyek'));
    expect((folds, taps), (2, 1));
  });
}
