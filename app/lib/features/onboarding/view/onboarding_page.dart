// First use, on every device: Sora's orb stays put and speaks each step (prerecorded clips, no tokens); only the
// text and buttons below it slide. welcome → info → each missing permission (the engine's) → voice → done.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/core/config.dart';
import 'package:sora/ui/voice/orb_size.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/assist_bridge.dart';
import 'package:sora/ui/voice/voice_glow.dart';
import 'package:sora/ui/voice/voice_ring.dart';

/// Per permission: Sora's clip (`assets/onboarding/<clip>.pcm`), also the shape the orb takes (`ringShapes`).
const _permClip = {
  'Mikrofon': 'mic',
  if (glassesEnabled) 'Bluetooth': 'bluetooth',
  'Lokasi': 'location',
  'Notifikasi app': 'notif',
  'Baca notifikasi (pesan)': 'notif_read',
  'Kontak': 'contacts',
  'Telepon': 'phone',
  'Kalender': 'calendar',
  'Tampil di atas app lain': 'overlay',
};

/// A phone can't work without these, so onboarding has no "Lewati" for them. A computer asks for no permission
/// itself (macOS asks when the mic opens) and reaches the glasses over USB/WiFi too, so none is required there.
final _required = Platform.isAndroid ? {'Mikrofon', if (glassesEnabled) 'Bluetooth'} : const <String>{};

/// The onboarding's steps, in order: welcome → info (when there is something to ask) → each missing permission →
/// the phone's assistant → voice → glasses → done. The glasses step only exists while the glasses do.
List<String> onboardingSteps({
  required List<String> missing,
  required bool permissionsOnly,
  required bool android,
}) => [
  'welcome',
  // nothing to ask for (a computer, usually): no "a few permissions first" step
  if (missing.isNotEmpty) 'info',
  ...missing,
  if (android) 'assistant', // Sora as the phone's assistant (gesture over any app); skipped if it is
  if (!permissionsOnly) 'voice',
  // after voice: that step started the Bluetooth link the camera preview comes over
  if (glassesEnabled && !permissionsOnly) 'glasses',
  'done',
];

/// First use, one screen. The orb stays put and speaks each step; only the text and buttons below it slide.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  late final Engine _engine = context.read<EngineCubit>().engine;
  // an account set up elsewhere (it has a voiceprint) only asks for what this device is missing
  late final bool _permissionsOnly = context.read<AppCubit>().state.permissionsOnly;
  late final List<String> _steps = onboardingSteps(
    missing: _engine.setupSteps,
    permissionsOnly: _permissionsOnly,
    android: Platform.isAndroid,
  );
  int _i = 0;
  DateTime _talkingUntil = DateTime(0); // the clip playing ends then: the bottom glow follows it
  bool _recorded = false; // the voice step only ends after a recording actually ran
  bool _denied = false; // a required permission was refused: send them to the system settings instead
  late final AppLifecycleListener _life;
  SoraView? get _v => _engine.view;

  String get _step => _steps[_i];

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onView);
    // back from the system settings: a permission granted there moves on by itself
    _life = AppLifecycleListener(
      onResume: () async {
        if (_step == 'assistant') {
          if (await AssistBridge.isAssistant() && mounted && _step == 'assistant') _next();
          return;
        }
        await _engine.refreshPermissions();
        if (mounted && _engine.permissions[_step] == true) _next();
      },
    );
    _enter();
  }

  void _onView() {
    final v = _v;
    if (v == null || !mounted) return;
    setState(() {});
    if (v.enrollStep > 0) _recorded = true;
    if (_step == 'voice' && _recorded && v.voice >= 0 && v.enrollStep == 0) _next();
  }

  @override
  void dispose() {
    _engine.play(Uint8List(0)); // stop a clip still playing
    _engine.removeListener(_onView);
    _life.dispose();
    super.dispose();
  }

  /// Plays the step's clip; resolves once it has played out.
  Future<void> _say(String clip) async {
    final pcm = (await rootBundle.load('assets/onboarding/$clip.pcm')).buffer.asUint8List();
    _engine.play(pcm);
    final length = Duration(milliseconds: pcm.length * 1000 ~/ 48000 + 300); // 24 kHz × 2 bytes
    _talkingUntil = DateTime.now().add(length);
    await Future.delayed(length);
  }

  Future<void> _enter() async {
    final step = _step;
    final session = context.read<AppCubit>().state.session ?? '';
    if (step == 'glasses') return; // no clip recorded for it
    if (step == 'assistant' && await AssistBridge.isAssistant()) {
      if (mounted && _step == step) _next(); // already the phone's assistant: nothing to ask
      return;
    }
    final clip = _permClip[step] ?? (step == 'welcome' && !Platform.isAndroid ? 'welcome_pc' : step);
    await _say(clip);
    // Sora's own voice must not end up in the recording: the mic opens only after she has finished.
    if (step == 'voice' && mounted && _step == 'voice') {
      // the brain's first snapshot says whether this device can record at all (a computer without a mic)
      for (var i = 0; i < 50 && _engine.view == null && _engine.voiceBlocked.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // first use records afresh, even if an old voiceprint survived (an update over a dev install)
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
    context.read<Analytics>().event('permission', {'name': name, 'granted': _engine.permissions[name] == true ? 'yes' : 'no'});
    if (_engine.permissions[name] == true) {
      _next();
    } else if (_required.contains(name)) {
      setState(() => _denied = true);
    } else {
      _next();
    }
  }

  Widget _page(TextTheme t, {required String title, required Widget body, required List<Widget> actions}) => Column(
    key: ValueKey(_i),
    children: [
      Text(title, style: t.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      body,
      const Spacer(),
      ...actions,
    ],
  );

  Widget _content(TextTheme t) {
    Text body(String s) => Text(s, textAlign: TextAlign.center, style: t.bodyLarge);
    Widget primary(String label, VoidCallback onTap) => SizedBox(
      width: double.infinity,
      child: FilledButton(onPressed: onTap, child: Text(label)),
    );
    switch (_step) {
      case 'welcome':
        return _page(
          t,
          title: 'Hai, aku Sora',
          body: body(
            'Asisten pribadimu di ${Platform.isAndroid ? 'HP-mu' : 'komputermu'}. Panggil "Sora", lalu bilang yang kamu mau.',
          ),
          actions: [primary('Mulai', _next)],
        );
      case 'info':
        return _page(
          t,
          title: 'Beberapa izin dulu',
          body: body('Supaya Sora bisa membantu, ada beberapa izin yang dibutuhkan. Dijelaskan satu per satu.'),
          actions: [primary('Oke, lanjut', _next)],
        );
      case 'voice':
        final v = _v;
        final recording = v != null && v.enrollStep > 0;
        final blocked = _engine.voiceBlocked;
        if (!recording && blocked.isNotEmpty) {
          return _page(t, title: 'Kenalan dengan suaramu', body: body(blocked), actions: [primary('Lanjut', _next)]);
        }
        return _page(
          t,
          title: 'Kenalan dengan suaramu',
          body: Column(
            spacing: 8,
            children: [
              body(recording ? 'Rekam ${v.enrollStep}/${v.enrollTotal}: ucapkan' : 'Dengarkan Sora dulu, ya.'),
              if (recording) Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
            ],
          ),
          actions: const [],
        );
      case 'assistant':
        return _page(
          t,
          title: 'Jadikan Sora asisten default',
          body: body('Lalu tahan tombol power (atau usap dari sudut bawah) di app mana pun, dan tanya tentang yang ada di layar.'),
          actions: [
            primary('Pilih Sora', AssistBridge.openSettings),
            TextButton(onPressed: _next, child: const Text('Lewati')),
          ],
        );
      case 'glasses':
        return _page(
          t,
          title: 'Punya kacamata Sorarin?',
          body: body('Pasangkan sekarang supaya Sora ikut di kacamata. Bisa juga nanti lewat menu Kacamata.'),
          actions: [
            primary('Pasangkan', () async {
              await context.push('/glasses/pair');
              if (mounted) _next();
            }),
            TextButton(onPressed: _next, child: const Text('Lewati')),
          ],
        );
      case 'done':
        return _page(
          t,
          title: 'Semua siap!',
          body: body('Panggil "Sora" kapan saja kamu butuh.'),
          actions: [primary('Mantap! Lanjut ke home', () => context.read<AppCubit>().finishOnboarding())],
        );
      default:
        final name = _step;
        return _page(
          t,
          title: name,
          body: body(
            _denied ? 'Izin ini wajib. Aktifkan di pengaturan HP, lalu kembali ke sini.' : capabilityWhy[name] ?? '',
          ),
          actions: [
            primary(_denied ? 'Buka pengaturan HP' : 'Izinkan', _grant),
            if (!_required.contains(name)) TextButton(onPressed: _next, child: const Text('Lewati')),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final speaking = (_v?.speakLevel ?? 0) > 0.02;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            // the home screen's bottom glow, here following Sora's voice
            Positioned.fill(
              child: IgnorePointer(
                child: VoiceGlow(
                  level: () => _v?.speakLevel ?? 0,
                  active: () => DateTime.now().isBefore(_talkingUntil),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
              child: Column(
                children: [
                  VoiceRing(
                    state: _step == 'voice' && !speaking
                        ? VoiceRingState.listening
                        : speaking
                        ? VoiceRingState.speaking
                        : VoiceRingState.idle,
                    level: _engine.voiceLevel,
                    size: orbSize(context),
                    shape: _permClip[_step], // the orb becomes the permission's icon
                  ),
                  const SizedBox(height: 40),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      transitionBuilder: (child, a) {
                        // the incoming step slides in from the right, the outgoing one leaves to the left
                        final incoming = child.key == ValueKey(_i);
                        final from = Offset(incoming ? 0.15 : -0.15, 0);
                        return FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(begin: from, end: Offset.zero).animate(a),
                            child: child,
                          ),
                        );
                      },
                      child: _content(t),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      for (var j = 0; j < _steps.length; j++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          width: j == _i ? 16 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: j == _i ? t.bodyLarge?.color : t.bodyLarge?.color?.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
