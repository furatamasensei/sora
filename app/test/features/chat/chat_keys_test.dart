import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/view/chat_view.dart';
import 'package:sora/features/chat/data/chat_event.dart';

import 'chat_cubit_test.dart' show FakeBridge;
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import '../home/home_layout_test.dart' show FakeEngine;


Future<ChatCubit> pumpDesktop(WidgetTester t, FakeBridge bridge) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final cubit = ChatCubit(bridge: bridge, events: const Stream<ChatEvent>.empty());
  addTearDown(cubit.close);
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  cubit.emit(
    cubit.state.copyWith(
      messages: const [ChatMessage(id: 0, fromUser: false, text: 'Hai!', status: ReplyStatus.done)],
    ),
  );
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(
        body: MultiBlocProvider(
          providers: [BlocProvider.value(value: cubit), BlocProvider<EngineCubit>(create: (_) => EngineCubit(FakeEngine()))],
          child: const ChatView(),
        ),
      ),
    ),
  );
  await t.tap(find.byType(TextField));
  return cubit;
}

void main() {
  testWidgets('Enter sends a message on a computer keyboard', (t) async {
    final bridge = FakeBridge();
    await pumpDesktop(t, bridge);
    await t.enterText(find.byType(TextField), 'halo');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(bridge.calls, ['send:halo']);
    expect(find.text('halo'), findsOneWidget, reason: 'the message went out and the field cleared');
  });

  testWidgets('Shift+Enter keeps the line, it does not send', (t) async {
    final bridge = FakeBridge();
    await pumpDesktop(t, bridge);
    await t.enterText(find.byType(TextField), 'baris satu');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(bridge.calls, isEmpty);
  });

  testWidgets('Esc stops a reply, and clears a draft when nothing is being written', (t) async {
    final bridge = FakeBridge();
    final cubit = await pumpDesktop(t, bridge);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: const [ChatMessage(id: 1, fromUser: false, text: '', status: ReplyStatus.writing)],
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(bridge.calls, ['stop']);

    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: const [ChatMessage(id: 0, fromUser: false, text: 'Hai!', status: ReplyStatus.done)],
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'draf');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller?.text, isEmpty);
  });
}
