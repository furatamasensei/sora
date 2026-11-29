// Sora's home on every device: the orb with its menu. What differs per platform (permissions, the link to the
// glasses, the brain) comes from the `Engine`; the flow before it (sign-in, onboarding) is the app cubit's.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/app_cubit.dart';
import '../../../core/widgets/device_icon.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/shimmer.dart';
import '../../../core/widgets/theme_switch.dart';
import '../../../ui/voice/orb_size.dart';
import '../../../ui/voice/orb_with_text.dart';
import '../../../ui/voice/transcript.dart';
import '../../../ui/voice/voice_glow.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../auth/view/widgets/avatar.dart';
import 'widgets/enroll_view.dart';
import '../../todo/view/todo_lists_page.dart';
import 'widgets/home_drawer.dart';
import 'widgets/log_overlay.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => BlocListener<AppCubit, AppState>(
    // a later launch with permissions missing opens their page once
    listenWhen: (a, b) => b.askPermissions && !a.askPermissions,
    listener: (context, _) {
      context.read<AppCubit>().permissionsAsked();
      context.push('/permissions');
    },
    // no field of its own: a keyboard on a page above must not rebuild it
    child: IgnoreKeyboard(
      child: BlocBuilder<EngineCubit, EngineState>(
      // Off screen (another page on top), skip Rust's ~10 snapshots a second: each rebuilt this whole page (15-20 ms
      // in debug) and starved the visible page's animations (the keyboard rising under a budget field stuttered).
      buildWhen: (_, _) => TickerMode.valuesOf(context).enabled,
      builder: (context, s) {
        final engine = context.read<EngineCubit>().engine;
        final v = s.view;
        if (v != null && v.enrollStep > 0 && v.aiMissing.isEmpty) return EnrollView(state: s, engine: engine);
        final t = Theme.of(context).textTheme;
        return Scaffold(
          drawer: const HomeDrawer(),
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(child: IgnorePointer(child: VoiceGlow(level: engine.micLevel, active: () => engine.addressed))),
                OrbWithText(
                  orb: VoiceRing(state: s.ringState, level: engine.voiceLevel, size: orbSize(context)),
                  children: [
                    if (v != null && s.showHeard) Transcript(v.heard, v.heardId),
                    if (v != null && v.listen == 'busy' && !s.speaking && v.activity.isNotEmpty) Shimmer(child: Text(v.activity, style: t.bodyLarge)),
                    if (v != null && v.aiMissing.isNotEmpty) Text(v.aiHint, textAlign: TextAlign.center),
                    if (s.blocked.isNotEmpty) Text(s.blocked, textAlign: TextAlign.center),
                    if (v != null && v.aiMissing.isEmpty && s.glassesListening) Text('Kacamata yang mendengarkan', style: t.bodySmall),
                  ],
                ),
                Positioned(
                  left: 8,
                  top: 8,
                  // Builder: openDrawer needs a context under this Scaffold
                  child: Builder(
                    builder: (ctx) => IconButton(tooltip: 'Menu', icon: const Icon(TablerIcons.menu2, size: 20), onPressed: () => Scaffold.of(ctx).openDrawer()),
                  ),
                ),
                Positioned(
                  right: 8,
                  top: 8,
                  child: IconButton(
                    tooltip: 'Profil',
                    icon: Avatar(context.select((AppCubit c) => c.state.profile), radius: 18),
                    onPressed: () => context.push('/profile'),
                  ),
                ),
                if (v != null && v.notice.isNotEmpty)
                  Positioned(
                    top: 56,
                    left: 16,
                    right: 16,
                    child: Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: ListTile(
                        leading: const Icon(TablerIcons.alertCircle),
                        title: Text(v.notice),
                        trailing: IconButton(icon: const Icon(TablerIcons.x), onPressed: engine.clearNotice),
                      ),
                    ),
                  ),
                const Positioned(left: 24, bottom: 18, child: ThemeSwitch()),
                Positioned(
                  right: 32,
                  bottom: 32,
                  child: Row(
                    spacing: 21,
                    children: [for (final d in s.devices) DeviceIcon(icon: d.icon, label: d.label, on: d.on, detail: d.detail)],
                  ),
                ),
                // full width bar: left+right, never a fixed width, or GTK reports the window as that wide
                if (v != null)
                  // clears the theme switch (bottom 18) and the device row (bottom 32)
                  Positioned(left: 8, right: 8, bottom: 84, child: LogOverlay(v.log)),
                // the to-do page built once offstage, so its first open has no delay
                const TodoWarmup(),
              ],
            ),
          ),
        );
      },
    ),
    ),
  );
}
