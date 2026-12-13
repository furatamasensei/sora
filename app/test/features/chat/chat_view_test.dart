import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/theme.dart';
import 'package:sora/core/widgets/shimmer.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/view/chat_view.dart';
import 'package:sora/features/chat/data/chat_event.dart';
import 'package:sora/ui/voice/mic_waveform.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'chat_cubit_test.dart' show FakeBridge;
import '../home/home_layout_test.dart' show FakeEngine;

class _FakeEngine extends Engine {
  void push(SoraView v) => publish(v);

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

SoraView _view({String listen = 'awake', double micLevel = 0.5, double speakLevel = 0.0, double voice = 0.4}) => SoraView(
  listen: listen,
  heard: '',
  heardId: 0,
  speakLevel: speakLevel,
  micLevel: micLevel,
  userVoice: micLevel > 0.2,
  enrollStep: 0,
  enrollTotal: 3,
  enrollLine: '',
  aiMissing: const [],
  aiHint: '',
  activity: '',
  reply: '',
  voice: voice,
  wake: 'sora',
  providers: '',
  hasTts: true,
  speak: true,
  log: const [],
  notice: '',
  signedOut: false,
);

ChatEvent _ev(String kind, {String session = 's1', int id = 0, String text = '', String turns = ''}) =>
    ChatEvent(kind: kind, session: session, id: id, text: text, turns: turns);

void main() {
  testWidgets('far up a long chat a button jumps back to the newest message', (t) async {
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
    addTearDown(cubit.close);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: [for (var i = 0; i < 200; i++) ChatMessage(id: i, fromUser: i.isEven, text: 'pesan $i', status: ReplyStatus.done)],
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
    final button = find.byTooltip('Ke pesan terbaru');
    bool shown() => t.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity))).opacity == 1;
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
        messages: [for (var i = 0; i < 200; i++) ChatMessage(id: i, fromUser: i.isEven, text: 'pesan $i', status: ReplyStatus.done)],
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
    final button = find.byTooltip('Ke pesan terbaru');
    bool shown() => t.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity))).opacity == 1;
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

  testWidgets('voice mode transforms composer inline and shows listening indicator above it', (t) async {
    SharedPreferences.setMockInitialValues({'voice_offered': true}); // the first-use voice offer is its own test
    final events = StreamController<ChatEvent>();
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: events.stream);
    final engine = _FakeEngine()..push(_view(listen: 'awake', micLevel: 0.5));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    cubit.emit(
      cubit.state.copyWith(
        messages: const [
          ChatMessage(id: 0, fromUser: true, text: 'pesan 0', status: ReplyStatus.done),
          ChatMessage(id: 1, fromUser: false, text: 'balasan 1', status: ReplyStatus.done),
        ],
      ),
    );

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: engineCubit),
            ],
            child: const ChatView(),
          ),
        ),
      ),
    );

    await t.tap(find.byTooltip('Mode suara'));
    await t.pump(); // the mic and the offer are checked first
    expect(bridge.calls, ['voice:true']);

    events.add(_ev('mode', text: 'voice'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));

    expect(find.text('pesan 0'), findsOneWidget);
    expect(find.text('balasan 1'), findsOneWidget);

    final pillFinder = find.byWidgetPredicate(
      (w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(28),
    );
    expect(pillFinder, findsOneWidget);

    expect(find.byTooltip('Lampirkan'), findsNothing);
    expect(find.descendant(of: pillFinder, matching: find.byType(LiveOrb)), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.descendant(of: pillFinder, matching: find.byType(MicWaveform)), findsOneWidget);
    expect(find.byTooltip('Kirim'), findsNothing);
    expect(find.byTooltip('Mode suara'), findsNothing);

    final stopBtn = find.byTooltip('Hentikan mode suara');
    expect(stopBtn, findsOneWidget);
    expect(find.descendant(of: stopBtn, matching: find.byIcon(TablerIcons.playerStopFilled)), findsOneWidget);
    final stopIconBtn = find.descendant(of: pillFinder, matching: find.byType(IconButton));
    expect(stopIconBtn, findsOneWidget);
    final btnWidget = t.widget<IconButton>(stopIconBtn);
    expect(btnWidget.style?.backgroundColor?.resolve({}), const Color(0xFFE53935));
    expect(btnWidget.style?.foregroundColor?.resolve({}), Colors.white);

    final listeningText = find.text('Sora mendengarkan');
    expect(listeningText, findsOneWidget);
    expect(find.ancestor(of: listeningText, matching: find.byType(Shimmer)), findsOneWidget);

    final composerRect = t.getRect(pillFinder);
    final textRect = t.getRect(listeningText);
    final indicatorOrb = find.byWidgetPredicate(
      (w) => w is LiveOrb && !t.widgetList(find.descendant(of: pillFinder, matching: find.byType(LiveOrb))).contains(w),
    );
    expect(indicatorOrb, findsOneWidget);
    final orbRect = t.getRect(indicatorOrb);
    expect(orbRect.right, lessThanOrEqualTo(textRect.left));
    expect(orbRect.bottom, lessThanOrEqualTo(composerRect.top));
    expect(textRect.bottom, lessThanOrEqualTo(composerRect.top));
  });

  testWidgets('voice mode shows spoken user bubble and streaming reply directly on screen', (t) async {
    final events = StreamController<ChatEvent>();
    final cubit = ChatCubit(bridge: FakeBridge(), events: events.stream);
    final engine = _FakeEngine()..push(_view(listen: 'awake', micLevel: 0.4));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: engineCubit),
            ],
            child: const ChatView(),
          ),
        ),
      ),
    );

    events.add(_ev('mode', text: 'voice'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.text('Sora mendengarkan'), findsOneWidget);

    events
      ..add(_ev('user', id: 0, text: 'halo sora'))
      ..add(_ev('start', id: 1));
    engine.push(_view(listen: 'busy', micLevel: 0.0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));

    expect(find.text('halo sora'), findsOneWidget);
    final userBubble = t.widget<Container>(find.ancestor(of: find.text('halo sora'), matching: find.byType(Container)).first);
    expect((userBubble.decoration! as BoxDecoration).borderRadius, BorderRadius.circular(20));
    expect(find.text('Sora mendengarkan'), findsNothing, reason: 'hidden while Sora is busy answering');

    events
      ..add(_ev('part', id: 1, text: 'Halo juga!'))
      ..add(_ev('done', id: 1, text: 'Halo juga!'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Halo juga!'), findsOneWidget);

    engine.push(_view(listen: 'awake', micLevel: 0.2));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(find.text('Sora mendengarkan'), findsOneWidget);
  });

  testWidgets('tapping red stop button stops reply, exits voice mode, and restores text composer', (t) async {
    final events = StreamController<ChatEvent>();
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: events.stream);
    final engine = _FakeEngine()..push(_view(listen: 'awake', micLevel: 0.5));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: engineCubit),
            ],
            child: const ChatView(),
          ),
        ),
      ),
    );

    events.add(_ev('mode', text: 'voice'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));

    await t.tap(find.byTooltip('Hentikan mode suara'));
    expect(bridge.calls, containsAll(['stop', 'voice:false']));

    events.add(_ev('mode', text: 'text'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Lampirkan'), findsOneWidget);
    expect(find.byTooltip('Mode suara'), findsOneWidget);
    expect(find.byTooltip('Kirim'), findsOneWidget);
    expect(find.byType(MicWaveform), findsNothing);
    expect(find.text('Sora mendengarkan'), findsNothing);
  });

  testWidgets('voice mode transitions are animated (no instant pop-in or snap-out)', (t) async {
    final events = StreamController<ChatEvent>();
    final cubit = ChatCubit(bridge: FakeBridge(), events: events.stream);
    final engine = _FakeEngine()..push(_view(listen: 'awake', micLevel: 0.4));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: engineCubit),
            ],
            child: const ChatView(),
          ),
        ),
      ),
    );

    final pillFinder = find.byWidgetPredicate(
      (w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(28),
    );

    // Enter voice mode: check mid-transition (~110ms)
    events.add(_ev('mode', text: 'voice'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 110));

    final listeningText = find.text('Sora mendengarkan');
    expect(listeningText, findsOneWidget);
    final enterFade = t.widget<FadeTransition>(find.ancestor(of: listeningText, matching: find.byType(FadeTransition)).first);
    expect(enterFade.opacity.value, greaterThan(0.0));
    expect(enterFade.opacity.value, lessThan(1.0), reason: 'listening indicator fades in, never pops instantly');

    final micFinder = find.byTooltip('Mode suara');
    expect(micFinder, findsOneWidget, reason: 'mic button slides/fades out smoothly instead of vanishing');
    final micOpacity = t.widget<Opacity>(find.ancestor(of: micFinder, matching: find.byType(Opacity)).first);
    expect(micOpacity.opacity, greaterThan(0.0));
    expect(micOpacity.opacity, lessThan(1.0));

    final primaryButtons = find.descendant(
      of: pillFinder,
      matching: find.byWidgetPredicate((w) => w is IconButton && w.tooltip != 'Mode suara' && w.tooltip != 'Lampirkan'),
    );
    expect(primaryButtons, findsOneWidget);
    final midColor = t.widget<IconButton>(primaryButtons).style?.backgroundColor?.resolve({});
    expect(midColor, isNot(strongAction.backgroundColor?.resolve({})));
    expect(midColor, isNot(stopAction.backgroundColor?.resolve({})));

    // Settle enter transition
    await t.pump(const Duration(milliseconds: 250));
    expect(enterFade.opacity.value, 1.0);
    expect(find.byTooltip('Mode suara'), findsNothing);
    expect(t.widget<IconButton>(primaryButtons).style?.backgroundColor?.resolve({}), stopAction.backgroundColor?.resolve({}));

    // Exit voice mode: check mid-transition (~90ms)
    events.add(_ev('mode', text: 'text'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));

    expect(listeningText, findsOneWidget, reason: 'listening indicator stays visible while fading out');
    final exitFade = t.widget<FadeTransition>(find.ancestor(of: listeningText, matching: find.byType(FadeTransition)).first);
    expect(exitFade.opacity.value, greaterThan(0.0));
    expect(exitFade.opacity.value, lessThan(1.0));

    // Settle exit transition
    await t.pump(const Duration(milliseconds: 260));
    expect(listeningText, findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Mode suara'), findsOneWidget);
    expect(find.byTooltip('Kirim'), findsOneWidget);
  });

  testWidgets('reply state changes and new messages animate smoothly', (t) async {
    final events = StreamController<ChatEvent>();
    final cubit = ChatCubit(bridge: FakeBridge(), events: events.stream);
    final engine = _FakeEngine()..push(_view(listen: 'idle', micLevel: 0.0));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });

    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: engineCubit),
            ],
            child: const ChatView(),
          ),
        ),
      ),
    );

    // First message arrives: animated entrance
    events
      ..add(_ev('user', id: 0, text: 'tes'))
      ..add(_ev('start', id: 1));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    final msgFade = t.widget<FadeTransition>(find.ancestor(of: find.text('tes'), matching: find.byType(FadeTransition)).first);
    expect(msgFade.opacity.value, greaterThan(0.0));
    expect(msgFade.opacity.value, lessThan(1.0));

    await t.pump(const Duration(milliseconds: 250));

    // Reply completes: actions bar fades/expands in smoothly
    events
      ..add(_ev('part', id: 1, text: 'Halo'))
      ..add(_ev('done', id: 1, text: 'Halo'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));

    final copyFinder = find.byTooltip('Salin');
    expect(copyFinder, findsOneWidget);
    final actionsFade = t.widget<FadeTransition>(find.ancestor(of: copyFinder, matching: find.byType(FadeTransition)).first);
    expect(actionsFade.opacity.value, greaterThan(0.0));
    expect(actionsFade.opacity.value, lessThan(1.0));

    await t.pump(const Duration(milliseconds: 250));
    expect(actionsFade.opacity.value, 1.0);
    // the buttons sit under the reply's start, not centred across the chat
    expect(t.getTopLeft(copyFinder).dx, lessThanOrEqualTo(t.getTopLeft(find.text('Halo', findRichText: true)).dx));
  });

  /// A chat for the composer's own buttons; the cubits sit above the app so a pushed page finds them too.
  Future<void> pumpChat(WidgetTester t, ChatCubit cubit, EngineCubit engineCubit) => t.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: cubit),
        BlocProvider.value(value: engineCubit),
      ],
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: const Scaffold(body: ChatView()),
      ),
    ),
  );

  testWidgets('the first voice use offers the owner\'s voice once', (t) async {
    SharedPreferences.setMockInitialValues({});
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
    final engine = _FakeEngine()..push(_view(listen: 'idle', micLevel: 0, voice: -1));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
    });
    await pumpChat(t, cubit, engineCubit);

    await t.tap(find.byTooltip('Mode suara'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Kenali suaramu?'), findsOneWidget);

    await t.tap(find.text('Nanti saja'));
    await t.pump();
    await t.pump(const Duration(seconds: 1)); // the theme's page transition, closing
    expect(find.text('Kenali suaramu?'), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('voice_offered'), isTrue);
    expect(cubit.state.voice, isTrue, reason: '"Later" still starts voice mode');
    cubit.setVoice(false);
    await t.pump();

    // voice mode again: it is not offered a second time
    await t.tap(find.byTooltip('Mode suara'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Kenali suaramu?'), findsNothing);
  });

  testWidgets('a recorded voice: voice mode starts with no offer', (t) async {
    SharedPreferences.setMockInitialValues({});
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: const Stream<ChatEvent>.empty());
    final engine = _FakeEngine()..push(_view(listen: 'idle', micLevel: 0, voice: 0.4));
    final engineCubit = EngineCubit(engine);
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
    });
    await pumpChat(t, cubit, engineCubit);

    await t.tap(find.byTooltip('Mode suara'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Kenali suaramu?'), findsNothing);
    expect(bridge.calls, contains('voice:true'));
  });

  testWidgets('back in voice mode ends voice mode instead of leaving', (t) async {
    final events = StreamController<ChatEvent>();
    final bridge = FakeBridge();
    final cubit = ChatCubit(bridge: bridge, events: events.stream);
    final engineCubit = EngineCubit(_FakeEngine()..push(_view(listen: 'awake', micLevel: 0)));
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
      await events.close();
    });
    await pumpChat(t, cubit, engineCubit);
    events.add(_ev('mode', text: 'voice'));
    await t.pump();
    expect(cubit.state.voice, isTrue);

    expect(await t.binding.handlePopRoute(), isTrue, reason: 'the pop is taken, the app stays open');
    await t.pump();
    expect(bridge.calls, contains('voice:false'));
  });

  testWidgets('slash suggestions sit in a card above the pill, one line each; a picked command goes into the field', (t) async {
    SharedPreferences.setMockInitialValues({});
    final cubit = ChatCubit(bridge: FakeBridge(), events: const Stream<ChatEvent>.empty());
    final engineCubit = EngineCubit(_FakeEngine()..push(_view(listen: 'idle', micLevel: 0)));
    addTearDown(() async {
      await cubit.close();
      await engineCubit.close();
    });
    await pumpChat(t, cubit, engineCubit);
    final pill = find.byWidgetPredicate(
      (w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(28),
    );
    final height = t.getSize(pill).height;

    await t.enterText(find.byType(TextField), '/ca');
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    // the command and its hint on one row
    final row = find.textContaining('/catat', findRichText: true).first;
    expect(row, findsOneWidget);
    expect(t.getSize(pill).height, height, reason: 'the list does not grow the pill');
    expect(t.getBottomLeft(row).dy, lessThan(t.getTopLeft(pill).dy), reason: 'the list is above the pill');
    expect(t.getSize(find.ancestor(of: row, matching: find.byType(ListView))).width, lessThan(t.getSize(pill).width));

    await t.tap(row);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '/catat ', reason: 'the command is typed into the field, ready for the rest');
    expect(field.controller!.selection.baseOffset, '/catat '.length);
    expect(
      find.textContaining('/catat', findRichText: true).evaluate().where((e) => e.widget is RichText && e.findAncestorWidgetOfExactType<ListView>() != null),
      isEmpty,
      reason: 'the list closes once a command is chosen',
    );
    expect(t.getSize(pill).height, height);
  });
}
