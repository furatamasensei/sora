// Sora's home on every device: a chat with Sora (text by default, voice from the mic button). What differs per
// platform (permissions, the link to the glasses, the brain) comes from the `Engine`; the flow before it (sign-in,
// onboarding) is the app cubit's. Only the small parts that follow Sora's live state (the orb, notices, voice mode)
// listen to the engine's ~10 snapshots a second; the chat has its own cubit.
import 'package:flutter_advanced_drawer/flutter_advanced_drawer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/app_cubit.dart';
import '../../../core/widgets/device_icon.dart';
import '../../../core/widgets/shimmer.dart';
import '../../../core/widgets/theme_switch.dart';
import '../../../ui/voice/orb_size.dart';
import '../../../ui/voice/orb_with_text.dart';
import '../../../ui/voice/transcript.dart';
import '../../../ui/voice/voice_glow.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../auth/view/widgets/avatar.dart';
import '../../chat/bloc/chat_cubit.dart';
import '../../chat/data/sessions_repository.dart';
import '../../chat/view/chat_view.dart';
import '../../todo/view/todo_lists_page.dart';
import 'widgets/enroll_view.dart';
import 'widgets/home_drawer.dart';
import 'widgets/log_overlay.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    // every app start opens a new, empty conversation (old ones are in the drawer)
    create: (context) => ChatCubit(rate: context.read<SessionsRepository>().rate),
    child: BlocListener<AppCubit, AppState>(
      // a later launch with permissions missing opens their page once
      listenWhen: (a, b) => b.askPermissions && !a.askPermissions,
      listener: (context, _) {
        context.read<AppCubit>().permissionsAsked();
        context.push('/permissions');
      },
      child: BlocSelector<EngineCubit, EngineState, bool>(
        selector: (s) => s.view != null && s.view!.enrollStep > 0 && s.view!.aiMissing.isEmpty,
        builder: (context, enrolling) => enrolling
            ? BlocBuilder<EngineCubit, EngineState>(
                builder: (context, s) => EnrollView(state: s, engine: context.read<EngineCubit>().engine),
              )
            : const _Home(),
      ),
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  /// The orb's place in the app bar once the chat has messages, and whether it is flying there (or back).
  final _barSlot = GlobalKey();
  final _flying = ValueNotifier(false);

  /// The menu behind the screen: the screen shrinks and slides aside to show it.
  final _drawer = AdvancedDrawerController();

  @override
  void dispose() {
    _flying.dispose();
    _drawer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: _drawer,
      // Back closes the menu first
      builder: (context, v, child) => PopScope(
        canPop: !v.visible,
        onPopInvokedWithResult: (popped, _) => popped ? null : _drawer.hideDrawer(),
        child: child!,
      ),
      child: AdvancedDrawer(
        controller: _drawer,
        backdropColor: c.surfaceContainer,
        openRatio: 0.78,
        openScale: 0.88,
        animationCurve: Curves.easeOutCubic,
        animationDuration: const Duration(milliseconds: 280),
        childDecoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(28)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 24)],
        ),
        drawer: HomeDrawer(controller: _drawer),
        child: _screen(),
      ),
    );
  }

  Widget _screen() => Scaffold(
    body: SafeArea(
      child: Stack(
        children: [
          Column(
            children: [
              _TopBar(orbSlot: _barSlot, flying: _flying, drawer: _drawer),
              Expanded(
                child: ChatView(empty: const _Greeting(), barSlot: _barSlot, flying: _flying),
              ),
            ],
          ),
          const _Notice(),
          const _VoiceMode(),
          // the to-do page built once offstage, so its first open has no delay
          const TodoWarmup(),
        ],
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.orbSlot, required this.flying, required this.drawer});
  final GlobalKey orbSlot;
  final ValueNotifier<bool> flying;
  final AdvancedDrawerController drawer;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(
        children: [
          IconButton(tooltip: 'Menu', icon: const Icon(TablerIcons.menu2, size: 20), onPressed: drawer.showDrawer),
          // the orb comes up here from the empty chat with the first message
          SizedBox.square(
            key: orbSlot,
            dimension: 34,
            child: BlocSelector<ChatCubit, ChatState, bool>(
              selector: (s) => s.messages.isNotEmpty,
              builder: (context, talking) => ValueListenableBuilder(
                valueListenable: flying,
                builder: (context, f, _) => talking && !f ? const LiveOrb() : const SizedBox.shrink(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('Sora', style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          if (wide) ...[
            BlocBuilder<EngineCubit, EngineState>(
              buildWhen: (a, b) => a.devices != b.devices,
              builder: (context, s) => Row(
                spacing: 21,
                children: [
                  for (final d in s.devices) DeviceIcon(icon: d.icon, label: d.label, on: d.on, detail: d.detail),
                ],
              ),
            ),
            const SizedBox(width: 16),
            const ThemeSwitch(),
          ],
          IconButton(
            tooltip: 'Profil',
            icon: Avatar(context.select((AppCubit c) => c.state.profile), radius: 16),
            onPressed: () => context.push('/profile'),
          ),
        ],
      ),
    );
  }
}

/// The empty chat: a greeting, or why Sora is not ready yet.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) => BlocBuilder<EngineCubit, EngineState>(
    buildWhen: (a, b) => a.view?.aiMissing != b.view?.aiMissing || a.blocked != b.blocked,
    builder: (context, s) {
      final t = Theme.of(context).textTheme;
      final v = s.view;
      final note = v != null && v.aiMissing.isNotEmpty ? v.aiHint : s.blocked;
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          note.isNotEmpty ? note : 'Halo! Ada yang bisa aku bantu?',
          style: note.isNotEmpty ? t.bodyMedium : t.headlineSmall,
          textAlign: TextAlign.center,
        ),
      );
    },
  );
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) => BlocSelector<EngineCubit, EngineState, String>(
    selector: (s) => s.view?.notice ?? '',
    builder: (context, notice) => notice.isEmpty
        ? const SizedBox.shrink()
        : Positioned(
            top: 56,
            left: 16,
            right: 16,
            child: Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(TablerIcons.alertCircle),
                title: Text(notice),
                trailing: IconButton(
                  icon: const Icon(TablerIcons.x),
                  onPressed: context.read<EngineCubit>().engine.clearNotice,
                ),
              ),
            ),
          ),
  );
}

/// Voice mode: the orb large in the middle over the chat, listening; what Sora hears and does below it.
class _VoiceMode extends StatelessWidget {
  const _VoiceMode();

  @override
  Widget build(BuildContext context) => BlocSelector<ChatCubit, ChatState, bool>(
    selector: (s) => s.voice,
    builder: (context, voice) => IgnorePointer(
      ignoring: !voice,
      child: AnimatedOpacity(
        opacity: voice ? 1 : 0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: voice ? 1 : 0.92,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          child: voice ? const _VoiceStage() : const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _VoiceStage extends StatelessWidget {
  const _VoiceStage();

  @override
  Widget build(BuildContext context) {
    final engine = context.read<EngineCubit>().engine;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: VoiceGlow(level: engine.micLevel, active: () => engine.addressed),
            ),
          ),
          BlocBuilder<EngineCubit, EngineState>(
            builder: (context, s) {
              final v = s.view;
              final t = Theme.of(context).textTheme;
              return OrbWithText(
                orb: VoiceRing(state: s.ringState, level: engine.voiceLevel, size: orbSize(context)),
                children: [
                  if (v != null && s.showHeard) Transcript(v.heard, v.heardId),
                  if (v != null && v.listen == 'busy' && !s.speaking && v.activity.isNotEmpty)
                    Shimmer(child: Text(v.activity, style: t.bodyLarge)),
                ],
              );
            },
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              tooltip: 'Kembali ke teks',
              icon: const Icon(TablerIcons.x),
              onPressed: () => context.read<ChatCubit>().setVoice(false),
            ),
          ),
          // the log, for development, where it was on the old home
          BlocSelector<EngineCubit, EngineState, List<String>>(
            selector: (s) => s.view?.log ?? const [],
            builder: (context, log) => Positioned(left: 8, right: 8, bottom: 24, child: LogOverlay(log)),
          ),
        ],
      ),
    );
  }
}
