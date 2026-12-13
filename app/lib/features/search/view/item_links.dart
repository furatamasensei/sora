// Where a search result or a reminder goes: the chat, that agenda day, the task itself, the note, or Keuangan. One
// place, so both pages open an item the same way.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/l10n.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../chat/bloc/chat_cubit.dart';
import '../../home/view/widgets/home_drawer.dart' show openPage;
import '../../notes/bloc/notes_cubit.dart';
import '../../notes/data/notes_repository.dart';
import '../../todo/bloc/todo_list_cubit.dart';
import '../../todo/bloc/todo_lists_cubit.dart';
import '../../todo/data/todo_repository.dart';

/// Opens a stored conversation and goes back to it.
void openConversation(BuildContext context, String id) {
  context.read<ChatCubit>().open(id);
  context.go('/');
}

/// The Agenda page on [day], the event itself there. Agenda and Keuangan are sidebar workspaces (shell branches):
/// pushing one over a page pushed from outside the shell (search, notifications) duplicates the shell's page keys
/// and the navigator asserts, so these switch to the workspace instead.
void openAgendaDay(BuildContext context, DateTime day) {
  context.go('/agenda', extra: DateTime(day.year, day.month, day.day));
}

/// The to-do list's page, with the task at [path] open beside it (a phone pushes the task's own page instead).
void openTodoTask(BuildContext context, {required String list, required List<String> path}) {
  final repo = context.read<TodoRepository>();
  final snap = repo.snapshot;
  final lists = TodoListsCubit(repo);
  final cubit = TodoListCubit(
    repo: repo,
    calendar: context.read<CalendarRepository>(),
    name: list,
    items: snap?.lists[list] ?? const [],
  );
  unawaited(
    openPage(
      context,
      '/todo/list',
      extra: (
        cubit: cubit,
        lists: lists,
        name: list,
        tags: snap?.tags ?? const <String, String>{},
        showDone: true,
        onChanged: (items) => lists.changed(list, items),
        task: path,
      ),
    ),
  );
}

/// The note's editor, over a cubit made from the notes already in memory (no load: the note is there on the first
/// frame).
void openNote(BuildContext context, String id) {
  final cubit = NotesCubit(context.read<NotesRepository>(), l10n: context.l10n);
  unawaited(openPage(context, '/notes/edit', extra: (cubit: cubit, id: id)));
}

/// Keuangan, where the record lives.
void openFinance(BuildContext context) => context.go('/finance');
