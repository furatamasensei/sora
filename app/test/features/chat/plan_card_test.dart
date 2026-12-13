import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/view/chat_view.dart';
import 'package:sora/features/chat/view/widgets/plan_card.dart';

import 'chat_cubit_test.dart' show FakeBridge;
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import '../home/home_layout_test.dart' show FakeEngine;

String _plan({String id = 'p1', String tool = 'sheets', String? app}) => jsonEncode({
  'id': id,
  'tool': tool,
  'app': ?app,
  'kind': 'Saran pengeditan pada spreadsheet',
  'file': {'name': 'Laporan Kas Rina', 'url': 'https://docs.google.com/spreadsheets/d/abc'},
  'steps': ['Duplikasi tab November 2026 menjadi Desember 2026', 'Isi baris 1: 1 Desember | Regular Class Meeting'],
});

Widget _app(Widget child, ChatCubit cubit) => MultiBlocProvider(
  providers: [BlocProvider.value(value: cubit), BlocProvider<EngineCubit>(create: (_) => EngineCubit(FakeEngine()))],
  child: MaterialApp(
    localizationsDelegates: flutterMaterialDelegates,
    supportedLocales: appLocales,
    locale: const Locale('id'),
    home: Scaffold(body: child),
  ),
);

void _size(WidgetTester t, Size size, {double scale = 1}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

Future<ChatCubit> showCard(
  WidgetTester t, {
  String? nextUser,
  Size size = const Size(400, 900),
  double scale = 1,
  String tool = 'sheets',
  String? app,
}) async {
  _size(t, size, scale: scale);
  final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<Never>.empty());
  addTearDown(cubit.close);
  await t.pumpWidget(
    _app(
      SingleChildScrollView(
        child: PlanCard(_plan(tool: tool, app: app), nextUser: nextUser, onAnswer: cubit.send),
      ),
      cubit,
    ),
  );
  return cubit;
}

void main() {
  testWidgets('the tool, kind, file and numbered steps are drawn', (t) async {
    await showCard(t);
    expect(find.text('Saran pengeditan pada spreadsheet'), findsOneWidget);
    expect(find.text('Google Sheets'), findsOneWidget);
    expect(find.text('Laporan Kas Rina'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('Duplikasi tab November 2026 menjadi Desember 2026'), findsOneWidget);
    expect(find.text('2.'), findsOneWidget);
    expect(find.text('Isi baris 1: 1 Desember | Regular Class Meeting'), findsOneWidget);
    expect(find.text('Batal'), findsOneWidget);
    expect(find.text('Konfirmasi'), findsOneWidget);
  });

  testWidgets('one tap sends exactly one answer marker', (t) async {
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: const Stream<Never>.empty());
    addTearDown(cubit.close);
    await t.pumpWidget(
      _app(SingleChildScrollView(child: PlanCard(_plan(), nextUser: null, onAnswer: cubit.send)), cubit),
    );

    await t.tap(find.text('Konfirmasi'));
    await t.pump();
    expect(bridge.calls, ['send:[[plan:p1:ok]]']);

    await t.tap(find.text('Konfirmasi'), warnIfMissed: false);
    await t.pump();
    expect(bridge.calls.length, 1, reason: 'both buttons are off after one tap');
  });

  testWidgets('Batal sends the no marker', (t) async {
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: const Stream<Never>.empty());
    addTearDown(cubit.close);
    await t.pumpWidget(
      _app(SingleChildScrollView(child: PlanCard(_plan(), nextUser: null, onAnswer: cubit.send)), cubit),
    );

    await t.tap(find.text('Batal'));
    await t.pump();
    expect(bridge.calls, ['send:[[plan:p1:no]]']);
  });

  testWidgets('a later ordinary turn makes the card expired', (t) async {
    await showCard(t, nextUser: 'ganti barisnya jadi 3 seat');
    expect(find.text('Kedaluwarsa'), findsOneWidget);
    expect(find.text('Konfirmasi'), findsNothing);
    expect(find.text('Batal'), findsNothing);
  });

  testWidgets('an ok answer shows the confirmed chip, a no answer the cancelled one', (t) async {
    await showCard(t, nextUser: '[[plan:p1:ok]]\nbaris 1 sudah diisi');
    expect(find.text('Dikonfirmasi'), findsOneWidget);
    expect(find.text('Konfirmasi'), findsNothing);

    await showCard(t, nextUser: '[[plan:p1:no]]');
    expect(find.text('Dibatalkan'), findsOneWidget);
  });

  testWidgets('a plan answer in the conversation is a small bubble, never the marker', (t) async {
    _size(t, const Size(420, 900));
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<Never>.empty());
    addTearDown(cubit.close);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: [
          const ChatMessage(id: 0, fromUser: true, text: 'tambah baris di sheet payroll'),
          ChatMessage(id: 1, fromUser: false, text: 'Siap.\n\n```plan\n${_plan()}\n```'),
          const ChatMessage(id: 2, fromUser: true, text: '[[plan:p1:ok]]\nbaris 1: Ani'),
        ],
      ),
    );
    await t.pumpWidget(_app(const ChatView(), cubit));
    await t.pump();
    expect(find.text('Dikonfirmasi'), findsOneWidget, reason: 'the card shows its final state');
    expect(find.text('Konfirmasi'), findsOneWidget, reason: 'the answer bubble reads as its word only');
    expect(find.textContaining('[[plan:'), findsNothing);
    expect(find.textContaining('baris 1: Ani'), findsNothing);
  });

  testWidgets('a connector plan shows the app name and the generic icon at phone width', (t) async {
    await showCard(t, size: const Size(360, 800), tool: 'linear', app: 'Linear');
    await t.pump();
    expect(find.text('Linear'), findsOneWidget);
    expect(find.text('linear'), findsNothing, reason: 'the raw connector id never reaches the screen');
    expect(t.takeException(), isNull, reason: 'no missing logo asset');
  });

  testWidgets('at 360 dp with 1.6x text the card does not overflow', (t) async {
    await showCard(t, size: const Size(360, 800), scale: 1.6);
    expect(find.text('Konfirmasi'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
