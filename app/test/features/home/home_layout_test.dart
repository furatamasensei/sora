import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/core/paging.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/home/view/home_page.dart';
import 'package:sora/features/home/view/home_shell.dart';
import 'package:sora/features/home/view/widgets/home_drawer.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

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

class FakeEngine extends Engine {
  @override
  List<DeviceStatus> get devices => const [];
  @override
  @override
  List<Capability> get capabilities => const [];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  String get blocked => '';
  @override
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
  @override
  @override
  void startEnroll() {}
  @override
  void forgetVoice() {}
  @override
  void setThreshold(double v) {}
  @override
  void setSpeak(bool on) {}
  @override
  void setVoiceprint(String json) {}
  @override
  void play(Uint8List pcm) {}
  @override
  void clearNotice() {}
  @override
  List<SettingsSection> get extraSettings => const [];
}

/// Home as it runs: the engine, the account, the stored conversations, the stores the drawer's reminders read, and the
/// offstage to-do warmup, all faked.
Future<void> pumpHome(WidgetTester t, {TodoLists? todoLists}) async {
  SharedPreferences.setMockInitialValues({});
  final app = _App();
  when(() => app.state).thenReturn(const AppState());
  when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
  final sessions = _Sessions();
  when(() => sessions.pageSnapshot()).thenReturn(null);

  when(() => sessions.page(cursor: any(named: 'cursor'))).thenAnswer((_) async => const CursorPage<SessionSummary>([]));
  final todo = _Todo();
  when(() => todo.warm).thenAnswer((_) => Completer<void>().future); // stays offstage
  when(() => todo.snapshot).thenReturn((
    lists: todoLists ?? <String, List<TodoItem>>{},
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
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: const HomeShell(location: '/', child: HomePage()),
        ),
      ),
    ),
  );
  await t.pump();
}

void size(WidgetTester t, double w, double h, {double text = 1}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  testWidgets('a wide window keeps the menu in a panel beside the content', (t) async {
    size(t, 1280, 800);
    await pumpHome(t);
    expect(t.takeException(), isNull);
    expect(find.byType(HomeDrawer), findsOneWidget);
    // in the panel, not behind a drawer: the rows start on screen
    final newChat = t.getTopLeft(find.text('Percakapan baru'));
    expect(newChat.dx, greaterThanOrEqualTo(0));
    expect(newChat.dx, lessThan(288));
    expect(find.byTooltip('Menu'), findsNothing, reason: 'the panel is always there');
    expect(find.text('Halo! Ada yang bisa aku bantu?'), findsOneWidget);
  });

  testWidgets('a phone keeps the swipe drawer, opened by the menu button', (t) async {
    size(t, 360, 740);
    await pumpHome(t);
    expect(t.takeException(), isNull);
    expect(find.byTooltip('Menu'), findsOneWidget);
  });

  testWidgets('home fits a phone at the largest text size', (t) async {
    size(t, 360, 740, text: 1.6);
    await pumpHome(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('home fits a desktop window at the largest text size', (t) async {
    size(t, 1280, 800, text: 1.6);
    await pumpHome(t);
    expect(t.takeException(), isNull);
  });
  testWidgets('the drawer offers search and notifications beside the logo, with a count only when something waits',
      (t) async {
    size(t, 1280, 800);
    await pumpHome(t);
    await t.pump();

    expect(find.byIcon(TablerIcons.search), findsOneWidget);
    expect(find.byIcon(TablerIcons.bell), findsOneWidget);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNothing);

    // the app opened again with one task due today, nothing read yet (a fresh tree: the badge counts on start)
    await t.pumpWidget(const SizedBox());
    final today = DateTime.now();
    await pumpHome(t, todoLists: {
      'kerja': [TodoItem('Susu', due: DateTime(today.year, today.month, today.day))],
    });
    await t.pump();
    await t.pump();
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
  });

}
