// The assistant card drawn by Flutter (its own small engine, entrypoint `assistCard` in main.dart) inside the system's
// assistant window (SoraSession.kt): the screen edges glow in the orb's colours, and a black glass card at the bottom
// shows the orb, Sora's status, what she heard and her reply. It holds no brain: the main engine's AssistBridge sends
// the view (`view`) and voice levels (`level`) through the session over `yui/card`.
import 'dart:math' as m;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ui/voice/edge_glow.dart';
import '../../../ui/voice/voice_ring.dart';

const _channel = MethodChannel('yui/card');

/// The orb's state for the card's state (`cardView` in assist_bridge.dart).
VoiceRingState cardRing(String? state) => switch (state) {
  'thinking' => VoiceRingState.processing,
  'speaking' => VoiceRingState.speaking,
  _ => VoiceRingState.listening,
};

/// Runs in the card engine: wires the channel; closing goes back to the session.
void runAssistCard() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AssistCardApp(onClose: () => _channel.invokeMethod('close'), channel: _channel));
}

class AssistCardApp extends StatefulWidget {
  const AssistCardApp({super.key, required this.onClose, this.channel, this.initial = const {'state': 'listening'}});
  final VoidCallback onClose;
  final MethodChannel? channel;
  final Map<String, String> initial;

  @override
  State<AssistCardApp> createState() => _AssistCardAppState();
}

class _AssistCardAppState extends State<AssistCardApp> {
  late Map<String, String> _view = widget.initial;
  // read every frame by the orb and the glow, so level updates repaint without rebuilding
  double _mic = 0, _voice = 0;

  @override
  void initState() {
    super.initState();
    widget.channel?.setMethodCallHandler((c) async {
      final a = (c.arguments as Map?)?.cast<String, Object?>() ?? const {};
      switch (c.method) {
        case 'view':
          setState(() => _view = a.map((k, v) => MapEntry(k, '${v ?? ''}')));
        case 'level':
          _mic = (a['mic'] as num?)?.toDouble() ?? 0;
          _voice = (a['voice'] as num?)?.toDouble() ?? 0;
      }
      return null;
    });
    widget.channel?.invokeMethod('ready'); // anything sent before this handler existed is sent again
  }

  @override
  Widget build(BuildContext context) {
    final note = _view['note'] ?? '', heard = _view['heard'] ?? '', reply = _view['reply'] ?? '';
    final status = note.isNotEmpty
        ? note
        : switch (_view['state']) {
            'thinking' => 'Berpikir…',
            'speaking' => 'Sora',
            _ => 'Mendengarkan…',
          };
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      theme: ThemeData(brightness: Brightness.dark, colorSchemeSeed: const Color(0xFF6750A4)),
      home: Builder(
        builder: (context) {
          final t = Theme.of(context).textTheme;
          final pad = MediaQuery.paddingOf(context);
          return Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                // the screen's edges glow in the orb's colours while the card is open
                Positioned.fill(child: IgnorePointer(child: EdgeGlow(level: () => m.max(_mic, _voice)))),
                // a tap above the card closes it, like other assistants
                Positioned.fill(
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onClose),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + pad.bottom),
                    child: GestureDetector(
                      onTap: () {}, // taps on the card stay on it
                      child: _Glass(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                // drawn at the app's size and scaled down: its halo blur is fixed in pixels, and at 44 it was cut off square
                                SizedBox.square(
                                  dimension: 48,
                                  child: FittedBox(
                                    child: VoiceRing(state: cardRing(_view['state']), level: () => _voice, size: 200),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(child: Text(status, style: t.titleMedium)),
                                IconButton(onPressed: widget.onClose, tooltip: 'Tutup', icon: const Icon(Icons.close)),
                              ],
                            ),
                            if (heard.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(heard, style: t.bodyMedium?.copyWith(color: Colors.white70)),
                              ),
                            if (reply.isNotEmpty)
                              ConstrainedBox(
                                // the reply never pushes the card past ~40% of the screen
                                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(reply, style: t.bodyLarge),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Black liquid glass: a dark, slightly see-through body with a sheen at the top and a light rim.
class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(28),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF2232328), Color(0xFA0A0A0D)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Padding(padding: const EdgeInsets.fromLTRB(20, 16, 8, 20), child: child),
    ),
  );
}
