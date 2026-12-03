// The menu panel stays beside the open page on a wide window; a phone keeps the swipe drawer and pushed pages.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/src/bindings/bindings.dart' show ChatEvent;
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/core/paging.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/home/view/home_page.dart';
import 'package:sora/features/home/view/home_shell.dart';
import 'package:sora/features/home/view/widgets/home_drawer.dart';
import 'package:sora/features/todo/data/todo_repository.dart';


import '../chat/chat_cubit_test.dart' show FakeBridge;
import 'home_layout_test.dart' show FakeEngine, size;

class _App extends Mock implements AppCubit {}

class _Sessions extends Mock implements SessionsRepository {}

class _Todo extends Mock implements TodoRepository {}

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
  final router = GoRouter(
    routes: [
      ShellRoute(
        builder: (_, state, child) => HomeShell(
          location: state.uri.path,
          chat: (_) => ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty()),
          child: child,
        ),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomePage()),
          GoRoute(
            path: '/agenda',
            builder: (_, _) => Scaffold(appBar: AppBar(title: const Text('Halaman agenda')), body: const SizedBox()),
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
        RepositoryProvider<SessionsRepository>.value(value: sessions),
        RepositoryProvider<TodoRepository>.value(value: todo),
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
    // and the way back to the chat is still there
    await t.tap(find.text('Percakapan baru'));
    await settle(t);
    expect(find.text('Halaman agenda'), findsNothing);
    expect(find.text('Halo! Ada yang bisa aku bantu?'), findsOneWidget);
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
}
