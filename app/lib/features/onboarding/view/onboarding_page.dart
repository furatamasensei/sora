// First use, every device: Sora's welcome, then done. Every permission is asked for at the moment it is used (see
// PermissionPage); the orb and the sliding page come from OnboardingFrame.
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sora/app/app_cubit.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/core/platform.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'onboarding_frame.dart';

export 'onboarding_frame.dart';

/// The onboarding's steps, in order: the welcome, then the last screen. Everything else is asked for where it is
/// used, so nobody walks a dozen screens before the chat.
const onboardingSteps = ['welcome', 'done'];

/// First use, one screen at a time. The orb stays put and speaks each step; only the text and buttons below slide.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  late final Engine _engine = context.read<EngineCubit>().engine;
  int _i = 0;
  DateTime _talkingUntil = DateTime(0); // the clip playing ends then: the bottom glow follows it

  String get _step => onboardingSteps[_i];

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onView);
    // after initState: the welcome clip looks up the locale, which throws inside initState (debug), and the throw
    // was swallowed as a missing clip, so the first page stayed silent
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter();
    });
  }

  void _onView() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _engine.play(Uint8List(0)); // stop a clip still playing
    _engine.removeListener(_onView);
    super.dispose();
  }

  Future<void> _enter() async {
    final clip = permissionClip[_step] ?? (_step == 'welcome' && !isAndroid ? 'welcome_pc' : _step);
    final played = await playOnboardingClip(_engine, Localizations.localeOf(context).languageCode, clip);
    if (played > Duration.zero) _talkingUntil = DateTime.now().add(played);
  }

  void _next() {
    if (_i == onboardingSteps.length - 1) return;
    setState(() => _i++);
    context.read<Analytics>().event('onboarding_step', {'step': _step});
    _enter();
  }

  Widget _content(TextTheme t) {
    Text body(String s) => Text(s, textAlign: TextAlign.center, style: t.bodyLarge);
    Widget primary(String label, VoidCallback onTap) => SizedBox(
      width: double.infinity,
      child: FilledButton(onPressed: onTap, child: Text(label)),
    );
    return switch (_step) {
      'welcome' => onboardingPage(
        t,
        title: context.l10n.onboardingWelcomeTitle,
        body: body(isAndroid ? context.l10n.onboardingWelcomeBodyPhone : context.l10n.onboardingWelcomeBodyComputer),
        actions: [primary(context.l10n.onboardingStart, _next)],
      ),
      _ => onboardingPage(
        t,
        title: context.l10n.onboardingDoneTitle,
        body: body(context.l10n.onboardingDoneBody),
        actions: [primary(context.l10n.onboardingDoneAction, () => context.read<AppCubit>().finishOnboarding())],
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final speaking = (_engine.view?.speakLevel ?? 0) > 0.02;
    return OnboardingFrame(
      pageKey: _i,
      body: _content(Theme.of(context).textTheme),
      shape: permissionClip[_step], // the orb becomes the permission's icon
      speaking: speaking,
      talking: () => DateTime.now().isBefore(_talkingUntil),
      dots: onboardingSteps.length,
      dotIndex: _i,
    );
  }
}
