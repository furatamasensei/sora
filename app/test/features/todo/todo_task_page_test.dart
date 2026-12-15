import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/todo/bloc/todo_list_cubit.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/view/todo_task_page.dart';
import 'package:sora/features/todo/view/widgets/add_task_card.dart';
import 'package:sora/features/todo/view/widgets/attachment_chip.dart';
import 'package:sora/features/todo/view/widgets/attachment_grid.dart';
import 'package:sora/features/todo/view/widgets/link_card.dart';
import 'package:sora/features/todo/view/widgets/task_header.dart';
import 'package:sora/features/todo/view/widgets/todo_item_tile.dart';
import 'package:sora/features/todo/view/widgets/tree_branch.dart';

import 'todo_cubit_test.dart' show MockCalendar, fakeRepo;

void main() {
  const pdf = TodoAttachment(id: 'f1', name: 'brief.pdf', mime: 'application/pdf');
  final task = TodoItem('proyek', tags: const ['kerja'], attachments: const [pdf], children: const [TodoItem('desain')]);

  Future<(TodoListCubit, List<String>)> open(WidgetTester t, {TodoItem? item}) async {
    // a tall phone: the whole page is built (the list builds only what is on screen)
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = {'b': [item ?? task]};
    final cubit = TodoListCubit(repo: fakeRepo(server), calendar: MockCalendar(), name: 'b');
    await cubit.load();
    final calls = <String>[];
    Future<void> rec(String s) async => calls.add(s);
    final actions = TodoTaskActions(
      toggle: (p, _) => rec('toggle ${p.join('/')}'),
      pickDue: (p, _) => rec('due ${p.join('/')}'),
      pickDate: (p, _) => rec('date ${p.join('/')}'),
      pickTime: (p, _) => rec('time ${p.join('/')}'),
      preview: (_) async => null,
      clearDue: (p) => rec('clear ${p.join('/')}'),
      tags: (p, _) => rec('tags ${p.join('/')}'),
      attach: (p) => rec('attach ${p.join('/')}'),
      openAttachment: (a) => rec('open ${a.name}'),
      removeAttachment: (p, a) => rec('unattach ${a.name}'),
      remove: (p, _) async {
        calls.add('remove ${p.join('/')}');
        await cubit.removeAt(p);
      },
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (c, _) => Scaffold(
            body: TextButton(
              onPressed: () => c.push('/todo/task', extra: (cubit: cubit, path: ['proyek'], tags: {'kerja': '#64B5F6'}, actions: actions, listArgs: null)),
              child: const Text('buka'),
            ),
          ),
        ),
        GoRoute(path: '/todo/task', builder: (_, s) => TodoTaskPage(args: s.extra! as TodoTaskArgs)),
      ],
    );
    await t.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
      ),
    );
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    return (cubit, calls);
  }

  testWidgets('shows the task, its attachment and subtasks; actions sit in the app bar', (t) async {
    final (_, calls) = await open(t);
    final title = find.descendant(of: find.byType(TaskHeader), matching: find.text('proyek'));
    expect(title, findsOneWidget);
    expect(find.text('kerja'), findsOneWidget);
    expect(find.text('brief.pdf'), findsOneWidget);
    expect(find.text('desain'), findsOneWidget);
    expect(find.widgetWithText(TodoItemTile, 'desain'), findsOneWidget, reason: 'the same tile as the list');
    expect(find.ancestor(of: find.widgetWithText(TodoItemTile, 'desain'), matching: find.byType(TreeBranch)), findsOneWidget,
        reason: 'subtasks hang on tree lines like the list page rows');
    expect(find.ancestor(of: find.byType(AddTaskCard), matching: find.byType(TreeBranch)), findsOneWidget, reason: 'the add row too');
    expect(find.byType(AttachmentChip), findsNothing, reason: 'attachments are a grid below, not header chips');
    expect(find.widgetWithText(AttachmentTile, 'brief.pdf'), findsOneWidget);
    // only delete stays in the app bar; everything else is tapped where it shows
    expect(find.byTooltip('Hapus'), findsOneWidget);
    for (final tip in ['Ubah', 'Atur tenggat', 'Tag', 'Lampiran']) {
      expect(find.byTooltip(tip), findsNothing, reason: tip);
    }
    await t.tap(find.text('kerja'));
    await t.tap(find.text('Tenggat'));
    await t.tap(find.text('brief.pdf'));
    await t.tap(find.text('Tambah')); // the attachments' add card
    expect(calls, ['tags proyek', 'due proyek', 'open brief.pdf', 'attach proyek']);
  });

  testWidgets('with no tags yet, the "Tag" chip adds them', (t) async {
    final (cubit, calls) = await open(t);
    await cubit.setTagsAt(['proyek'], const []);
    await t.pumpAndSettle();
    await t.tap(find.text('Tag'));
    expect(calls, ['tags proyek']);
  });

  testWidgets('a subtask opens its own page', (t) async {
    await open(t);
    await t.tap(find.text('desain'));
    await t.pumpAndSettle();
    expect(find.text('Subtask'), findsNothing, reason: 'subtasks nest one level');
    expect(find.descendant(of: find.byType(TaskHeader), matching: find.text('desain')), findsOneWidget);
  });

  testWidgets('rename keeps the page on the renamed task', (t) async {
    final (cubit, _) = await open(t);
    // a tap on the title edits it in place; Enter applies
    await t.tap(find.descendant(of: find.byType(TaskHeader), matching: find.text('proyek')));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'proyek'), 'proyek baru');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(cubit.state.items.single.text, 'proyek baru');
    expect(find.descendant(of: find.byType(TaskHeader), matching: find.text('proyek baru')), findsOneWidget);
  });

  testWidgets('delete asks, removes, and closes the page', (t) async {
    final (cubit, calls) = await open(t);
    await t.tap(find.byTooltip('Hapus'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus').last);
    await t.pumpAndSettle();
    expect(calls, ['remove proyek']);
    expect(cubit.state.items, isEmpty);
    expect(find.text('buka'), findsOneWidget);
  });

  testWidgets('a task removed elsewhere closes its page', (t) async {
    final (cubit, _) = await open(t);
    await cubit.removeAt(['proyek']);
    await t.pumpAndSettle();
    expect(find.text('buka'), findsOneWidget);
  });

  testWidgets('the date chip opens the date picker, the time chip the time picker: no menu in between', (t) async {
    final (_, calls) = await open(t, item: TodoItem('proyek', due: DateTime(2030, 1, 2, 9, 30)));
    await t.tap(find.text('09:30'));
    await t.pumpAndSettle();
    expect(find.byType(PopupMenuItem<bool>), findsNothing);
    await t.tap(find.textContaining('hari lagi'));
    await t.longPress(find.text('09:30'));
    expect(calls, ['time proyek', 'date proyek', 'clear proyek']);
  });

  testWidgets('a description is written under the title and saves when leaving the field', (t) async {
    final (cubit, _) = await open(t);
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Tambahkan deskripsi…'), 'pakai Figma');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(cubit.state.items.single.desc, 'pakai Figma');
  });

  testWidgets('reading order: title, chips, subtasks, then a full-width divider, description and attachments', (t) async {
    await open(t);
    final desc = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Tambahkan deskripsi…');
    final y = [find.text('proyek'), find.text('kerja'), find.byType(TodoItemTile), find.byType(Divider), find.text('Deskripsi Task'), desc, find.byType(AttachmentGrid)]
        .map((f) => t.getTopLeft(f.first).dy)
        .toList();
    expect(y, [...y]..sort(), reason: '$y');
    final page = t.getSize(find.byType(ListView).first).width;
    expect(t.getSize(find.byType(Divider).first).width, page, reason: 'full width');
  });

  testWidgets('links written in the description show as cards that open them', (t) async {
    final (_, calls) = await open(t, item: const TodoItem('proyek', desc: 'referensi https://dribbble.com/shots/1 ya'));
    expect(find.byType(LinkCard), findsOneWidget);
    expect(find.text('dribbble.com'), findsOneWidget);
    await t.tap(find.byType(LinkCard));
    expect(calls, ['open dribbble.com']);
  });

  testWidgets('the divider has the same gap above (from the add-subtask card) as below (to the eyebrow)', (t) async {
    await open(t);
    final above = t.getRect(find.byType(Divider).first).top - t.getRect(find.byType(AddTaskCard)).bottom;
    final below = t.getRect(find.text('Deskripsi Task')).top - t.getRect(find.byType(Divider).first).bottom;
    expect(above, below);
  });

  testWidgets('a subtask page: the same gap from the chips', (t) async {
    await open(t);
    await t.tap(find.text('desain'));
    await t.pumpAndSettle();
    final chips = find.byType(Wrap).first;
    final above = t.getRect(find.byType(Divider).first).top - t.getRect(chips).bottom;
    final below = t.getRect(find.text('Deskripsi Task')).top - t.getRect(find.byType(Divider).first).bottom;
    expect(above, below);
  });

  testWidgets('description and attachments are two sections: the description at least 150 tall, then a divider', (t) async {
    await open(t);
    expect(find.byType(Divider), findsNWidgets(2));
    final second = t.getRect(find.byType(Divider).at(1));
    expect(second.top - t.getRect(find.text('Deskripsi Task')).top, greaterThanOrEqualTo(150));
    expect(t.getRect(find.text('Lampiran')).top, greaterThan(second.bottom), reason: 'the attachments eyebrow below it');
    // the same 16 on both sides of this line too
    final above = second.top - t.getRect(find.byType(TextField).last).bottom;
    expect(above, greaterThanOrEqualTo(16));
    expect(t.getRect(find.text('Lampiran')).top - second.bottom, 16);
  });

  testWidgets('attachments are full-width cards, stacked; icon at the start, name beside it', (t) async {
    await open(t, item: const TodoItem('proyek', attachments: [
      TodoAttachment(id: 'a', name: 'satu.pdf', mime: 'application/pdf'),
      TodoAttachment(id: 'b', name: 'dua.pdf', mime: 'application/pdf'),
    ]));
    final width = t.getSize(find.byType(ListView).first).width - 32;
    final cards = find.byType(AttachmentTile);
    expect(t.getSize(cards.at(0)).width, width);
    expect(t.getTopLeft(cards.at(1)).dy, greaterThan(t.getTopLeft(cards.at(0)).dy), reason: 'stacked, not side by side');
    final icon = t.getCenter(find.descendant(of: cards.at(0), matching: find.byType(Icon)).first);
    final name = t.getCenter(find.text('satu.pdf'));
    expect(icon.dx, lessThan(name.dx), reason: 'icon beside the name');
    expect((icon.dy - name.dy).abs(), lessThan(12), reason: 'on one line, not above it');
    expect(t.getSize(find.ancestor(of: find.text('Tambah'), matching: find.byType(Card))).width, width, reason: 'the add card too');
  });
}
