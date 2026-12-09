// Sora's own frame: the orb stays put and the page under it slides. The first-use onboarding, the explanation before
// a permission is asked, and the voice offer all use it, so they look the same.
import 'package:flutter/services.dart' show ByteData, rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/ui/voice/orb_size.dart';
import 'package:sora/ui/voice/voice_glow.dart';
import 'package:sora/ui/voice/voice_ring.dart';

/// Per permission: Sora's clip (`assets/onboarding/<clip>.pcm`), also the shape the orb takes (`ringShapes`).
const permissionClip = {
  'Mikrofon': 'mic',
  'Lokasi': 'location',
  'Notifikasi app': 'notif',
  'Baca notifikasi (pesan)': 'notif_read',
  'Kontak': 'contacts',
  'Telepon': 'phone',
  'Tampil di atas app lain': 'overlay',
};

/// The clip for [clip] in the app language; a language without clips (e.g. a German device) uses English.
String onboardingClipAsset(String languageCode, String clip) =>
    'assets/onboarding/${const {'en', 'ja', 'pt', 'id'}.contains(languageCode) ? languageCode : 'en'}/$clip.pcm';

/// Plays the step's clip in the app's language; resolves with how long it played. No clip for that language (or any
/// other load failure) plays nothing: never another language.
Future<Duration> playOnboardingClip(
  Engine engine,
  String languageCode,
  String clip, {
  void Function(Duration length)? onStart,
}) async {
  final ByteData data;
  try {
    data = await rootBundle.load(onboardingClipAsset(languageCode, clip));
  } on FlutterError {
    return Duration.zero;
  }
  final pcm = data.buffer.asUint8List();
  engine.play(pcm);
  final length = Duration(milliseconds: pcm.length * 1000 ~/ 48000 + 300); // 24 kHz × 2 bytes
  onStart?.call(length);
  await Future<void>.delayed(length);
  return length;
}

/// A page in the frame: title, body and its buttons below; scrolls when big text or a small phone leaves no room.
Widget onboardingPage(TextTheme t, {required String title, required Widget body, required List<Widget> actions}) =>
    CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            children: [
              Text(title, style: t.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              body,
              const Spacer(),
              ...actions,
            ],
          ),
        ),
      ],
    );

bool _never() => false;

/// Sora's orb, the bottom glow following her voice, and the sliding page under it.
class OnboardingFrame extends StatelessWidget {
  const OnboardingFrame({
    super.key,
    required this.pageKey,
    required this.body,
    this.shape,
    this.speaking = false,
    this.listening = false,
    this.talking,
    this.dots = 0,
    this.dotIndex = 0,
  });

  /// A new page key slides the old body out and the new one in (the onboarding's step number).
  final Object pageKey;
  final Widget body;

  /// A `ringShapes` name the orb takes (a permission's shape).
  final String? shape;
  final bool speaking;

  /// Sora listens (the ring shows it) while she is not speaking.
  final bool listening;

  /// Her clip is playing now: the bottom glow follows it. Null: never.
  final bool Function()? talking;

  /// Step dots along the bottom; none when 0.
  final int dots;
  final int dotIndex;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final engine = context.read<EngineCubit>().engine;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            // the home screen's bottom glow, here following Sora's voice
            Positioned.fill(
              child: IgnorePointer(
                child: VoiceGlow(level: () => engine.view?.speakLevel ?? 0, active: talking ?? _never),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
              // a readable card on a wide window, the phone's own width below it
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    children: [
                      VoiceRing(
                        state: listening && !speaking
                            ? VoiceRingState.listening
                            : speaking
                            ? VoiceRingState.speaking
                            : VoiceRingState.idle,
                        level: engine.voiceLevel,
                        size: orbSize(context),
                        shape: shape, // the orb becomes the permission's icon
                      ),
                      const SizedBox(height: 40),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          transitionBuilder: (child, a) {
                            // the incoming page slides in from the right, the outgoing one leaves to the left
                            final incoming = child.key == ValueKey(pageKey);
                            final from = Offset(incoming ? 0.15 : -0.15, 0);
                            return FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                position: Tween(begin: from, end: Offset.zero).animate(a),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(key: ValueKey(pageKey), child: body),
                        ),
                      ),
                      if (dots > 0) ...[
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 6,
                          children: [
                            for (var j = 0; j < dots; j++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                width: j == dotIndex ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: j == dotIndex
                                      ? t.bodyLarge?.color
                                      : t.bodyLarge?.color?.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
