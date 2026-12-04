import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/todo_list_cubit.dart';
import '../bloc/todo_lists_cubit.dart';
import '../data/todo_item.dart';
import 'todo_task_page.dart';
import 'widgets/todo_list_card.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// What a list card hands its page.
typedef TodoListPageArgs = ({
  TodoListCubit cubit,

  /// The overview's cubit: the list's own meta (deadline, tags, description, attachments) lives there.
  TodoListsCubit lists,
  String name,
  Map<String, String> tags,
  bool showDone,
  ValueChanged<List<TodoItem>> onChanged,

  /// A task to open at once (a search result or a reminder pointed here).
  List<String>? task,
});

/// One list as a page, like a task's: its header, then the very rows the card shows when open (the same widget).
/// On a wide window the picked task opens beside the list instead of as a page of its own.
class TodoListPage extends StatefulWidget {
  const TodoListPage({super.key, required this.args});
  final TodoListPageArgs args;

  @override
  State<TodoListPage> createState() => _TodoListPageState();
}

class _TodoListPageState extends State<TodoListPage> {
  TodoTaskArgs? _selected;

  TodoListPageArgs get args => widget.args;

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.todoDeleteListTitle,
      body: l10n.todoDeleteListBody(args.name),
      action: l10n.todoDelete,
    );
    if (ok) await args.cubit.deleteList();
  }

  Widget _list() => Readable(
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 32),
      child: BlocBuilder<TodoListsCubit, TodoListsState>(
        bloc: args.lists,
        buildWhen: (a, b) => a.meta[args.name] != b.meta[args.name] || a.tags != b.tags || a.filter != b.filter,
        builder: (context, l) => BlocBuilder<TodoListCubit, TodoListState>(
          bloc: args.cubit,
          buildWhen: (a, b) => a.items != b.items,
          builder: (context, s) => TodoListCard(
            index: 0,
            name: args.name,
            items: s.items,
            page: true,
            cubit: args.cubit,
            tags: l.tags.isEmpty ? args.tags : l.tags,
            meta: l.meta[args.name],
            filter: l.filter,
            onMeta: (m) => args.lists.setMeta(args.name, m),
            showDone: args.showDone,
            onToggle: () {},
            onChanged: args.onChanged,
            initialTask: args.task,
            onDeleted: () => context.pop(),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = WindowSize.of(context) == WindowSize.expanded;
    final sel = _selected;
    return Scaffold(
      appBar: FadeAppBar(
        actions: [
          IconButton(tooltip: context.l10n.todoDeleteList, icon: const Icon(TablerIcons.trash), onPressed: () => _delete(context)),
        ],
      ),
      body: wide
          ? TaskOpener(
              open: (a) => setState(() => _selected = a),
              child: Row(
                children: [
                  Expanded(flex: 2, child: _list()),
                  const VerticalDivider(width: 1),
                  Expanded(
                    flex: 3,
                    child: sel == null
                        ? Center(child: Text(context.l10n.todoSelectTask, style: Theme.of(context).textTheme.bodyMedium))
                        : TodoTaskPage(
                            key: ValueKey(sel.path.join('/')),
                            args: sel,
                            onClose: () => setState(() => _selected = null),
                          ),
                  ),
                ],
              ),
            )
          : _list(),
    );
  }
}
