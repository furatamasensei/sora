import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/core/paging.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/features/home/view/home_page.dart';
import 'package:sora/features/home/view/home_shell.dart';
import 'package:sora/features/home/view/widgets/home_drawer.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

class _App extends Mock implements AppCubit {}

class _Sessions extends Mock implements SessionsRepository {}

class _Todo extends Mock implements TodoRepository {}

class FakeEngine extends Engine {
  @override
  List<DeviceStatus> get devices => const [];
  @override
  PairFeed? get pairFeed => null;
  @override
  List<Capability> get capabilities => const [];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  String get blocked => '';
  @override
  bool get glassesListening => false;
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
  @override
  String get linkText => '';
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

/// Home as it runs: the engine, the account, the stored conversations and the offstage to-do warmup, all faked.
Future<void> pumpHome(WidgetTester t) async {
  final app = _App();
  when(() => app.state).thenReturn(const AppState());
  when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
  final sessions = _Sessions();
  when(() => sessions.pageSnapshot()).thenReturn(null);

  when(() => sessions.page(cursor: any(named: 'cursor'))).thenAnswer((_) async => const CursorPage<SessionSummary>([]));
  final todo = _Todo();
  when(() => todo.warm).thenAnswer((_) => Completer<void>().future); // stays offstage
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
}
