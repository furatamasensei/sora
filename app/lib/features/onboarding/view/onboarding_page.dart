// First use, on every device: Sora's orb stays put and speaks each step (prerecorded clips, no tokens); only the
// text and buttons below it slide. welcome -> info -> each missing permission (the engine's) -> assistant -> voice -> done.
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/locale_cubit.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/core/platform.dart';
import 'package:sora/core/widgets/language_picker.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/assistant_role.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'onboarding_frame.dart';

export 'onboarding_frame.dart';

/// The onboarding's steps, in order: welcome -> info (when there is something to ask) -> each missing permission ->
/// the phone's assistant -> voice -> done.
List<String> onboardingSteps({required List<String> missing, required bool permissionsOnly, required bool android, bool voice = true}) => [
  'welcome',
  if (missing.isNotEmpty) 'info',
  ...missing,
  if (android) 'assistant',
  if (voice && !permissionsOnly) 'voice',
  'done',
];

/// First use, one screen at a time. The orb stays put and speaks each step; only the text and buttons below slide.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  late final Engine _engine = context.read<EngineCubit>().engine;
  late final bool _permissionsOnly = context.read<AppCubit>().state.permissionsOnly;
  late final List<String> _steps = onboardingSteps(
    missing: _engine.setupSteps,
    permissionsOnly: _permissionsOnly,
    android: isAndroid,
    voice: !isWeb,
  );
  int _i = 0;
  DateTime _talkingUntil = DateTime(0);
  bool _recorded = false;
  bool _denied = false;
  late final AppLifecycleListener _life;

  String get _step => _steps[_i];

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onView);
    _life = AppLifecycleListener(
      onResume: () async {
        if (_step == 'assistant') {
          if (await isDefaultAssistant() && mounted && _step == 'assistant') _next();
          return;
        }
        await _engine.refreshPermissions();
        if (mounted && _engine.permissions[_step] == true) _next();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter();
    });
  }

  void _onView() {
    final v = _engine.view;
    if (v == null || !mounted) return;
    setState(() {});
    if (v.enrollStep > 0) _recorded = true;
    if (_step == 'voice' && _recorded && v.voice >= 0 && v.enrollStep == 0) _next();
  }

  @override
  void dispose() {
    _engine.play(Uint8List(0));
    _engine.removeListener(_onView);
    _life.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final step = _step;
    final session = context.read<AppCubit>().state.session ?? '';
    final lang = Localizations.localeOf(context).languageCode;
    if (step == 'assistant' && await isDefaultAssistant()) {
      if (mounted && _step == step) _next();
      return;
    }
    final clip = permissionClip[step] ?? (step == 'welcome' && !isAndroid ? 'welcome_pc' : step);
    await playOnboardingClip(
      _engine,
      lang,
      clip,
      onStart: (len) => _talkingUntil = DateTime.now().add(len),
    );
    if (step == 'voice' && mounted && _step == 'voice') {
      for (var i = 0; i < 50 && _engine.view == null && _engine.voiceBlocked.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (_engine.voiceBlocked.isEmpty) _engine.forgetVoice();
      await _engine.start(session);
    }
  }

  void _next() {
    if (_i == _steps.length - 1) return;
    setState(() {
      _i++;
      _denied = false;
    });
    context.read<Analytics>().event('onboarding_step', {'step': _step});
    _enter();
  }

  Future<void> _grant() async {
    final name = _step;
    if (_denied) {
      await openAppSettings();
      return;
    }
    await _engine.grant(name);
    if (!mounted || _step != name) return;
    context.read<Analytics>().event('permission', {
      'name': name,
      'granted': _engine.permissions[name] == true ? 'yes' : 'no',
    });
    if (_engine.permissions[name] == true) {
      _next();
    } else if (_engine.requiredPermissions.contains(name)) {
      setState(() => _denied = true);
    } else {
      _next();
    }
  }

  Future<void> _pickLanguage() async {
    if (!await showLanguagePicker(context) || !mounted || _step != 'welcome') return;
    _engine.play(Uint8List(0));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _step == 'welcome') _enter();
    });
  }

  Widget _content(TextTheme t) {
    Text body(String s) => Text(s, textAlign: TextAlign.center, style: t.bodyLarge);
    Widget primary(String label, VoidCallback onTap) => SizedBox(
      width: double.infinity,
      child: FilledButton(onPressed: onTap, child: Text(label)),
    );
    switch (_step) {
      case 'welcome':
        final picked = context.watch<LocaleCubit>().state;
        final now = appLanguages[Localizations.localeOf(context).languageCode] ?? appLanguages['en']!;
        return onboardingPage(
          t,
          title: context.l10n.onboardingWelcomeTitle,
          body: body(isAndroid ? context.l10n.onboardingWelcomeBodyPhone : context.l10n.onboardingWelcomeBodyComputer),
          actions: [
            primary(context.l10n.onboardingStart, _next),
            TextButton.icon(
              icon: const Icon(TablerIcons.language, size: 18),
              label: Text(picked == null ? context.l10n.languageDevice : now),
              onPressed: _pickLanguage,
            ),
          ],
        );
      case 'info':
        return onboardingPage(
          t,
          title: context.l10n.onboardingInfoTitle,
          body: body(context.l10n.onboardingInfoBody),
          actions: [primary(context.l10n.onboardingOkContinue, _next)],
        );
      case 'voice':
        final v = _engine.view;
        final recording = v != null && v.enrollStep > 0;
        final blocked = _engine.voiceBlocked;
        if (!recording && blocked.isNotEmpty) {
          return onboardingPage(
            t,
            title: context.l10n.onboardingVoiceTitle,
            body: body(blocked),
            actions: [primary(context.l10n.onboardingContinue, _next)],
          );
        }
        return onboardingPage(
          t,
          title: context.l10n.onboardingVoiceTitle,
          body: Column(
            spacing: 8,
            children: [
              body(
                recording
                    ? context.l10n.onboardingVoiceRecord(v.enrollStep, v.enrollTotal)
                    : context.l10n.onboardingVoiceListen,
              ),
              if (recording) Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
              if (recording && v.enrollErrorText.isNotEmpty)
                Text(v.enrollErrorText, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error), textAlign: TextAlign.center),
            ],
          ),
          actions: const [],
        );
      case 'assistant':
        return onboardingPage(
          t,
          title: context.l10n.onboardingAssistantTitle,
          body: body(context.l10n.onboardingAssistantBody),
          actions: [
            primary(context.l10n.onboardingAssistantPick, openAssistantSettings),
            TextButton(onPressed: _next, child: Text(context.l10n.onboardingSkip)),
          ],
        );
      case 'done':
        return onboardingPage(
          t,
          title: context.l10n.onboardingDoneTitle,
          body: body(context.l10n.onboardingDoneBody),
          actions: [primary(context.l10n.onboardingDoneAction, () => context.read<AppCubit>().finishOnboarding())],
        );
      default:
        final name = _step;
        return onboardingPage(
          t,
          title: capabilityLabel(name),
          body: body(_denied ? context.l10n.onboardingRequiredPermission : capabilityWhy[name] ?? ''),
          actions: [
            primary(_denied ? context.l10n.onboardingOpenSettings : context.l10n.onboardingAllow, _grant),
            if (!_engine.requiredPermissions.contains(name)) TextButton(onPressed: _next, child: Text(context.l10n.onboardingSkip)),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final speaking = (_engine.view?.speakLevel ?? 0) > 0.02;
    return OnboardingFrame(
      pageKey: _i,
      body: _content(Theme.of(context).textTheme),
      shape: permissionClip[_step],
      speaking: speaking,
      listening: _step == 'voice',
      talking: () => DateTime.now().isBefore(_talkingUntil),
      dots: _steps.length,
      dotIndex: _i,
    );
  }
}
