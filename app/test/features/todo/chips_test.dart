import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:yui_companion/features/todo/data/todo_item.dart';
import 'package:yui_companion/features/todo/view/widgets/add_chip.dart';
import 'package:yui_companion/features/todo/view/widgets/attachment_chip.dart';
import 'package:yui_companion/features/todo/view/widgets/due_chips.dart';

void main() {
  testWidgets('the "+" chip and the attachment chip match the date chip: same height and fill', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DueChips(due: DateTime(2030), hasTime: false),
              AddChip(icon: TablerIcons.paperclip, label: 'Lampiran', onTap: () {}),
              AttachmentChip(const TodoAttachment(id: 'a', name: 'brief.pdf', mime: 'application/pdf'), onTap: () {}, onLongPress: () {}),
            ],
          ),
        ),
      ),
    );
    final h = [DueChips, AddChip, AttachmentChip].map((w) => t.getSize(find.byType(w)).height).toList();
    expect(h[1], h[0], reason: '+ chip');
    expect(h[2], h[0], reason: 'attachment chip');
    BoxDecoration deco(Type w) => t.widget<Container>(find.descendant(of: find.byType(w), matching: find.byType(Container)).first).decoration! as BoxDecoration;
    expect(deco(AddChip).color, deco(DueChips).color);
    expect(deco(AddChip).border, isNull);
    expect(deco(AttachmentChip).color, deco(DueChips).color);
  });
}
