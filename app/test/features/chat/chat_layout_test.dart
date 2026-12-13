import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/view/chat_view.dart';
import 'package:sora/features/chat/data/chat_event.dart';

import 'chat_cubit_test.dart' show FakeBridge;

class _MockEngineCubit extends MockCubit<EngineState> implements EngineCubit {}

class _MockEngine extends Mock implements Engine {}

Future<ChatCubit> pump(WidgetTester t, Size size, {double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
  addTearDown(cubit.close);
  final engine = _MockEngine();
  when(() => engine.voiceEnds).thenAnswer((_) => const Stream<String>.empty());
  final engineCubit = _MockEngineCubit();
  when(() => engineCubit.engine).thenReturn(engine);
  whenListen(engineCubit, const Stream<EngineState>.empty(), initialState: const EngineState());
  addTearDown(engineCubit.close);
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  cubit.emit(
    cubit.state.copyWith(
      messages: const [
        ChatMessage(id: 0, fromUser: true, text: 'halo sora', status: ReplyStatus.done),
        ChatMessage(
          id: 1,
          fromUser: false,
          text: 'Hai! Aku siap bantu. Mau mulai dari mana hari ini?',
          status: ReplyStatus.done,
        ),
      ],
    ),
  );
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: MultiBlocProvider(
        providers: [BlocProvider.value(value: cubit), BlocProvider<EngineCubit>.value(value: engineCubit)],
        child: const Scaffold(body: ChatView()),
      ),
    ),
  );
  await t.pumpAndSettle();
  return cubit;
}

void main() {
  testWidgets('a conversation fits a 360 dp phone', (t) async {
    await pump(t, const Size(360, 740));
    expect(t.takeException(), isNull);
    expect(find.text('halo sora'), findsOneWidget);
    expect(find.byTooltip('Kirim'), findsOneWidget, reason: 'the composer stays reachable');
  });

  testWidgets('a conversation fits a 360 dp phone at the largest text size', (t) async {
    await pump(t, const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('on a desktop window the chat keeps a readable column instead of stretching', (t) async {
    await pump(t, const Size(1280, 800));
    expect(t.takeException(), isNull);
    final reply = t.getRect(find.text('Hai! Aku siap bantu. Mau mulai dari mana hari ini?'));
    expect(reply.width, lessThanOrEqualTo(720), reason: "Sora's reply column is capped, not the window wide");
    expect(reply.width, greaterThan(300));
    expect(reply.left, greaterThanOrEqualTo(260), reason: 'the conversation is centered within the composer column');
    final bubble = t.getRect(find.text('halo sora'));
    expect(bubble.width, lessThanOrEqualTo(640), reason: 'an own message keeps a readable width too');
    expect(bubble.right, lessThanOrEqualTo(1020), reason: "the owner's messages stay within the composer column");
    expect(t.getRect(find.byType(TextField)).width, lessThanOrEqualTo(760), reason: 'the composer is centred');
  });

  testWidgets('on a phone the reply uses the whole width it has', (t) async {
    await pump(t, const Size(360, 740));
    final reply = t.getRect(find.text('Hai! Aku siap bantu. Mau mulai dari mana hari ini?'));
    expect(reply.width, lessThanOrEqualTo(328), reason: 'the page padding, and no cap narrower than the screen');
  });
}
