import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/view/chat_view.dart';
import 'package:sora/src/bindings/bindings.dart';

import 'chat_cubit_test.dart' show FakeBridge;

void main() {
  testWidgets('far up a long chat a button jumps back to the newest message', (t) async {
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
    addTearDown(cubit.close);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: [
          for (var i = 0; i < 200; i++)
            ChatMessage(id: i, fromUser: i.isEven, text: 'pesan $i', status: ReplyStatus.done),
        ],
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(value: cubit, child: const ChatView()),
        ),
      ),
    );
    final button = find.byTooltip('Ke pesan terbaru');
    bool shown() =>
        t.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity))).opacity == 1;
    expect(shown(), isFalse, reason: 'at the newest message');

    await t.fling(find.text('pesan 199'), const Offset(0, 3000), 3000);
    await t.pumpAndSettle();
    expect(shown(), isTrue, reason: 'more than a screen above');

    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('pesan 199'), findsOneWidget);
    expect(shown(), isFalse);

    // far up again, then another conversation opens: at its newest message, no button
    await t.fling(find.text('pesan 199'), const Offset(0, 3000), 3000);
    await t.pumpAndSettle();
    expect(shown(), isTrue);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(cubit.state.copyWith(session: 'lain'));
    await t.pumpAndSettle();
    expect(shown(), isFalse, reason: 'not left over from the last conversation');
    expect(find.text('pesan 199'), findsOneWidget);
  });

  testWidgets('a short scroll shows no button, and an own message brings the newest back', (t) async {
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
    addTearDown(cubit.close);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: [
          for (var i = 0; i < 200; i++)
            ChatMessage(id: i, fromUser: i.isEven, text: 'pesan $i', status: ReplyStatus.done),
        ],
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(value: cubit, child: const ChatView()),
        ),
      ),
    );
    final button = find.byTooltip('Ke pesan terbaru');
    bool shown() =>
        t.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity))).opacity == 1;
    await t.drag(find.text('pesan 199'), const Offset(0, 300));
    await t.pumpAndSettle();
    expect(shown(), isFalse, reason: 'a little way up');

    await t.fling(find.byType(ListView), const Offset(0, 3000), 3000);
    await t.pumpAndSettle();
    expect(shown(), isTrue);
    cubit.send('baru');
    await t.pumpAndSettle();
    expect(shown(), isFalse, reason: 'sending brings the newest message back');
    expect(find.text('baru'), findsOneWidget);
  });
}
