// The menu panel stays beside the open page on a wide window; a phone keeps the swipe drawer and pushed pages.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/chat/data/chat_event.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/core/paging.dart';
import 'package:sora/core/widgets/edge_fade.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/home/view/home_page.dart';
import 'package:sora/features/home/view/home_shell.dart';
import 'package:sora/features/home/view/widgets/home_drawer.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';


import '../chat/chat_cubit_test.dart' show FakeBridge;
import 'home_layout_test.dart' show FakeEngine, size;

/// The drawer's paid rows read the plan readout: nothing known yet.
class _Subscription extends Mock implements SubscriptionRepository {
  @override
  final last = ValueNotifier<Quota?>(null);
}

class _App extends Mock implements AppCubit {}

class _Sessions extends Mock implements SessionsRepository {}

class _Todo extends Mock implements TodoRepository {}

class _Agenda extends Mock implements AgendaRepository {}

class _Finance extends Mock implements FinanceRepository {}

class _Notes extends Mock implements NotesRepository {}

/// Home's orb animates forever, so pumpAndSettle never returns: one frame, then a second for route and drawer motion.
Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

/// The app's shape: a shell around home and sibling pages (a stub for the agenda: its own bar, like a real page).
Future<void> pumpApp(WidgetTester t) async {
  final app = _App();
  when(() => app.state).thenReturn(const AppState());
  when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
  final sessions = _Sessions();
  when(() => sessions.pageSnapshot()).thenReturn(null);

  when(() => sessions.page(cursor: any(named: 'cursor'))).thenAnswer((_) async => const CursorPage<SessionSummary>([]));
  final todo = _Todo();
  when(() => todo.warm).thenAnswer((_) => Completer<void>().future);
  when(() => todo.snapshot).thenReturn((
    lists: <String, List<TodoItem>>{},
    order: const <String>[],
    tags: const <String, String>{},
    meta: const <String, TodoMeta>{},
  ));
  final agenda = _Agenda();
  when(() => agenda.snapshot).thenReturn(null);
  when(() => agenda.changes).thenAnswer((_) => const Stream<void>.empty());
  final finance = _Finance();
  when(() => finance.snapshot).thenReturn(null);
  final notes = _Notes();
  when(() => notes.snapshot).thenReturn(null);
  final router = GoRouter(
    routes: [
      ShellRoute(
        builder: (_, state, child) => HomeShell(
          location: state.uri.path,
          chat: (_) => ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty()),
          child: child,
        ),
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => shell,
            branches: [
              StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => const HomePage())]),
              StatefulShellBranch(routes: [GoRoute(path: '/agenda', builder: (_, _) => const _StubAgendaPage())]),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<Analytics>.value(value: const NoAnalytics()),
        RepositoryProvider<SubscriptionRepository>.value(value: _Subscription()),
        RepositoryProvider<SessionsRepository>.value(value: sessions),
        RepositoryProvider<TodoRepository>.value(value: todo),
        RepositoryProvider<AgendaRepository>.value(value: agenda),
        RepositoryProvider<FinanceRepository>.value(value: finance),
        RepositoryProvider<NotesRepository>.value(value: notes),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AppCubit>.value(value: app),
          BlocProvider<EngineCubit>(create: (_) => EngineCubit(FakeEngine())),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
        ),
      ),
    ),
  );
  await settle(t);
}

void main() {
  testWidgets('wide: a page opened from the panel shows beside the panel, without a back button', (t) async {
    size(t, 1280, 800);
    await pumpApp(t);
    await t.tap(find.text('Agenda')); // the panel's row (see shellPageAgenda in the ARB)
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(HomeDrawer), findsOneWidget);
    expect(find.text('Halaman agenda'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    // the panel marks the open page
    final tile = t.widget<ListTile>(find.widgetWithText(ListTile, 'Agenda'));
    expect(tile.selected, isTrue);
    // and the way back to the chat is still there; returning to Agenda preserves its state without rebuilding
    await t.tap(find.text('Hitung: 0'));
    await settle(t);
    expect(find.text('Hitung: 1'), findsOneWidget);
    await t.tap(find.text('Percakapan baru'));
    await settle(t);
    expect(find.text('Halaman agenda'), findsNothing);
    expect(find.text('Halo! Ada yang bisa aku bantu?'), findsOneWidget);
    await t.tap(find.text('Agenda'));
    await settle(t);
    expect(find.text('Hitung: 1'), findsOneWidget);
  });

  testWidgets('phone: the drawer closes and the page is pushed over home with a back button', (t) async {
    size(t, 360, 740);
    await pumpApp(t);
    await t.tap(find.byTooltip('Menu'));
    await settle(t);
    await t.tap(find.text('Agenda'));
    await settle(t);
    expect(find.text('Halaman agenda'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.text('Halaman agenda'), findsNothing);
  });

  testWidgets('phone at the largest text size does not overflow', (t) async {
    size(t, 360, 740, text: 1.6);
    await pumpApp(t);
    await t.tap(find.byTooltip('Menu'));
    await settle(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('wide at the largest text size does not overflow with a page open', (t) async {
    size(t, 1280, 800, text: 1.6);
    await pumpApp(t);
    await t.tap(find.text('Agenda'));
    await settle(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('kept-alive branch updates FadeAppBar BackButton across go -> push -> pop -> go', (t) async {
    size(t, 1280, 800);
    await pumpApp(t);
    // 1. Visit Agenda via go() -> no BackButton
    await t.tap(find.text('Agenda'));
    await settle(t);
    expect(find.byType(BackButton), findsNothing);

    // 2. Return to chat via go(), then push Agenda -> kept-alive FadeAppBar must show BackButton
    await t.tap(find.text('Percakapan baru'));
    await settle(t);
    final ctx = t.element(find.byType(HomePage));
    unawaited(ctx.push('/agenda'));
    await settle(t);
    expect(find.text('Halaman agenda'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    // 3. Pop back to chat, then revisit Agenda via go() -> BackButton must disappear (no stale pop button)
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.text('Halaman agenda'), findsNothing);
    await t.tap(find.text('Agenda'));
    await settle(t);
    expect(find.text('Halaman agenda'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  });
}

class _StubAgendaPage extends StatefulWidget {
  const _StubAgendaPage();

  @override
  State<_StubAgendaPage> createState() => _StubAgendaPageState();
}

class _StubAgendaPageState extends State<_StubAgendaPage> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: FadeAppBar(title: const Text('Halaman agenda')),
    body: TextButton(onPressed: () => setState(() => _count++), child: Text('Hitung: $_count')),
  );
}
