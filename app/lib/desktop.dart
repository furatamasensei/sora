// Fenan on a computer: the Rust hub (native/hub) does the work; this only draws its `UiView`.
// Commands go to the hub as `UiCommand*` signals.
import 'dart:async';
import 'dart:math' as m;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:nativeapi/nativeapi.dart' as na;
import 'package:window_manager/window_manager.dart';

import 'src/bindings/bindings.dart';
import 'island.dart';
import 'main.dart' show islandMode, themeMode;
import 'voice_glow.dart';
import 'voice_ring.dart';

class DesktopHome extends StatefulWidget {
  const DesktopHome({super.key});

  @override
  State<DesktopHome> createState() => _DesktopHomeState();
}

class _DesktopHomeState extends State<DesktopHome> {
  /// Latest hub snapshot (~10×/s) and chat photos by id.
  UiView? _v;
  final _photos = <int, Uint8List>{};
  final _subs = <StreamSubscription>[];

  /// The transcript shows while there are new words or a voice, and fades 4 s into silence.
  bool _showHeard = false;
  Timer? _hideHeard;

  /// Last time the reply was audible: the ring stays "speaking" 0.8 s past it, through pauses between words.
  DateTime _spoke = DateTime(0);

  void _onView(UiView n) {
    if (n.speakLevel > 0.02) _spoke = DateTime.now();
    final old = _v;
    final changed = n.heard.isNotEmpty && (old == null || n.heard != old.heard || n.heardId != old.heardId);
    if (changed || (_showHeard && n.micSpeaking)) {
      _showHeard = true;
      _hideHeard?.cancel();
      _hideHeard = Timer(const Duration(seconds: 4), () => mounted ? setState(() => _showHeard = false) : null);
    }
    _v = n;
  }

  // ---- island: while Sora is working on something and her window is out of focus, the window turns into a
  // pill at the bottom centre of the screen, above everything (see island.dart); once she's done it goes
  // back to how it was. The window is hidden while it changes size and place: a window moved while shown
  // kept its last frame (the pill in the wrong spot) until Flutter drew the next one (seen on screen). ----
  bool _island = false, _busy = false, _focused = true;
  na.Rectangle? _saved; // the full window, to come back to
  bool _wasMax = false, _wasMin = false;
  Timer? _calm; // Sora quiet for a moment: the island goes
  na.ListenerId? _winListener;

  static na.Window? get _win => WindowManager.instance.getCurrent();

  static Rect _rect(na.Rectangle r) => Rect.fromLTWH(r.x, r.y, r.width, r.height);

  /// Thinking, using a tool, or her reply still playing.
  bool get _working =>
      _v?.listen == 'busy' || DateTime.now().difference(_spoke) < const Duration(milliseconds: 800);

  /// Called on every hub view and focus change: the island shows while she works out of focus, and
  /// leaves 1 s after (so the gap between thinking and speaking doesn't flicker it).
  void _syncIsland() {
    if (_busy) return;
    if (!_focused && _working) {
      _calm?.cancel();
      _calm = null;
      if (!_island) _setIsland(true);
    } else if (_island && _calm == null) {
      _calm = Timer(const Duration(seconds: 1), () {
        _calm = null;
        if (mounted && _island && !(!_focused && _working)) _setIsland(false);
      });
    }
  }

  /// Moves and resizes the native window, one step at a time in the order that keeps it on screen in
  /// between (see islandSizeFirst), each step waited for: GTK sends a move and a resize as two requests.
  static Future<void> _place(na.Window w, Rect r) async {
    Future<void> until(bool Function(Rect b) ok) async {
      // shortcut: polls ~1 s at most, then carries on; switch to the moved/resized events if that ever bites
      for (var i = 0; i < 120 && !ok(_rect(w.bounds)); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
    }

    void size() => w.setSize(na.Size(width: r.width, height: r.height), false);
    void move() => w.position = na.Point(x: r.left, y: r.top);
    final sizeFirst = islandSizeFirst(_rect(w.bounds), r);
    (sizeFirst ? size : move)();
    await until((b) => sizeFirst ? b.size == r.size : b.topLeft == r.topLeft);
    (sizeFirst ? move : size)();
    await until((b) => b == r);
  }

  Rect? get _workArea {
    final d = na.DisplayManager.instance.getPrimary();
    // shortcut: primary display only; use the window's own display once multi-monitor matters
    return d == null ? null : _rect(d.workArea);
  }

  void _showIsland(bool on) {
    islandMode.value = on;
    setState(() => _island = on);
  }

  /// Into the island (`on`) or back to the window as it was; `focus` brings it to the front (a tap on the pill).
  Future<void> _setIsland(bool on, {bool focus = false}) async {
    final w = _win, wa = _workArea;
    if (_busy || on == _island || w == null || wa == null || (!on && _saved == null)) return;
    _busy = true;
    _calm?.cancel();
    _calm = null;
    w.opacity = 0;
    // a frame for the compositor to hide it before anything changes
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (on) {
      _wasMin = w.isMinimized;
      _wasMax = w.isMaximized;
      if (_wasMin) w.restore();
      if (_wasMax) w.unmaximize();
      _saved = w.bounds;
    }
    // the island goes in before the window shrinks, out after it has grown: the full UI never lays out in the pill
    if (on) _showIsland(true);
    w.hasShadow = !on;
    w.isAlwaysOnTop = on;
    await _place(w, on ? islandWindowRect(islandPillRect(wa)) : _rect(_saved!));
    if (!on) _showIsland(false);
    if (!on && !focus && _wasMax) w.maximize();
    // the frame at the new size, on screen before the window shows again
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Back from the island without a tap: she was behind another window, but the restored window lands on
    // top of it (seen over YouTube) and there's no way to lower it, so it goes to the dock instead.
    if (!on && !focus) {
      w.minimize();
      // The window manager iconifies ~50 ms later; showing it before that flashed the full window (measured).
      for (var i = 0; i < 120 && !w.isMinimized; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
    }
    w.opacity = 1;
    if (focus) w.focus();
    _busy = false;
    if (mounted) _syncIsland();
  }

  @override
  void initState() {
    super.initState();
    _subs.add(
      UiView.rustSignalStream.listen((p) {
        setState(() => _onView(p.message));
        _syncIsland();
      }),
    );
    _subs.add(PhotoBlob.rustSignalStream.listen((p) => setState(() => _photos[p.message.id] = p.binary)));
    _winListener = na.WindowManager.instance.addListener((e) {
      if (!mounted) return;
      if (e is na.WindowFocusedEvent) _focused = true;
      if (e is na.WindowBlurredEvent) _focused = false;
      if (e is na.WindowFocusedEvent || e is na.WindowBlurredEvent) _syncIsland();
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _hideHeard?.cancel();
    _calm?.cancel();
    if (_winListener != null) na.WindowManager.instance.removeListener(_winListener!);
    super.dispose();
  }

  /// Loudness of the noise-cancelled mic, only while RNNoise thinks it's a human voice; the ring reads it every frame.
  double _voice() {
    final v = _v;
    if (v == null) return 0;
    // the user's voice, or the reply playing on the speaker
    // the reply at half strength: the full TTS level (0.6–0.9) bent the ring into spasms
    return m.max(_micLevel(), 0.5 * v.speakLevel);
  }

  /// Whether Sora is listening to the user: after the wake word (or during voice setup). Otherwise the
  /// ring and glow ignore the mic, so they don't look like they're always listening.
  bool _addressed() {
    final v = _v;
    return v != null && (v.listen == 'awake' || v.enrollStep > 0);
  }

  /// The user's voice alone (RNNoise-gated mic), for the glow at the bottom edge.
  double _micLevel() {
    final v = _v;
    return v != null && _addressed() && v.micVoice > 0.5 ? v.micLevel : 0.0;
  }

  /// The glow is the "Sora is listening" sign: on for as long as she listens after the wake word, rising
  /// with the voice while the user talks.
  bool _talking() => _addressed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cs = Theme.of(context).colorScheme;
      return Stack(
        children: [
          // The full UI stays mounted (at its own size) under the island, hidden, its animations stopped.
          Visibility(
            visible: !_island,
            maintainState: true,
            child: TickerMode(
              enabled: !_island,
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: box.maxWidth,
                maxWidth: _island ? _saved!.width : box.maxWidth,
                minHeight: box.maxHeight,
                maxHeight: _island ? _saved!.height : box.maxHeight,
                child: _fullPage(context),
              ),
            ),
          ),
          if (_island)
            Positioned(
              left: islandMargin,
              top: islandMargin,
              width: islandLong,
              height: islandThick,
              child: GestureDetector(
                onTap: () {
                  _focused = true; // the click focuses it; don't wait for the event to say so
                  _setIsland(false, focus: true);
                },
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(islandThick / 2),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 4))],
                  ),
                  child: _islandContent(context),
                ),
              ),
            ),
        ],
      );
    },
  );

  /// The chip: the orb, and next to it what's going on: what the user says while Sora listens, her reply
  /// while she speaks, what she's doing (shimmering) while she works, her last reply when idle.
  Widget _islandContent(BuildContext context) {
    final v = _v;
    final speaking = DateTime.now().difference(_spoke) < const Duration(milliseconds: 800);
    final listening = v?.listen == 'awake';
    final busy = v?.listen == 'busy' && !speaking;
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.25);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (String text, bool shimmer, Color? color) = v == null
        ? ('', false, null)
        : listening && _showHeard && v.heard.isNotEmpty
        ? (v.heard, false, null)
        : listening
        ? ('Mendengarkan…', true, null)
        : speaking && v.reply.isNotEmpty
        ? (v.reply, false, null)
        : busy
        ? (v.activity.isNotEmpty ? _capitalize(v.activity) : 'Berpikir…', true, null)
        : (v.reply, false, muted);
    final orb = SizedBox.square(
      dimension: islandThick,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: FittedBox(
          child: VoiceRing(
            state: speaking
                ? VoiceRingState.speaking
                : listening
                ? VoiceRingState.listening
                : busy
                ? VoiceRingState.processing
                : VoiceRingState.idle,
            level: _voice,
          ),
        ),
      ),
    );
    Widget label = Text(
      text,
      key: ValueKey(text),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style?.copyWith(color: color),
    );
    if (shimmer) label = _Shimmer(key: ValueKey('shimmer $text'), child: label);
    final animated = AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: label);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Row(
        children: [
          orb,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Align(alignment: Alignment.centerLeft, child: animated),
            ),
          ),
        ],
      ),
    );
  }

  static String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Widget _fullPage(BuildContext context) {
    final v = _v;
    // Mandatory voice setup gets its own page: nothing else until the owner's voice is recorded.
    if (v != null && v.enrollStep > 0) {
      return Scaffold(
        body: Column(
          children: [
            const _TitleBar(),
            Expanded(
              child: _OrbWithText(
                orb: VoiceRing(state: VoiceRingState.listening, level: _voice),
                children: [
                  if (_showHeard) _Transcript(v.heard, v.heardId),
                  Text(
                    'Rekam suara ${v.enrollStep}/${v.enrollTotal}: ucapkan',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  Text('"${v.enrollLine}"', style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          const _TitleBar(),
          Expanded(
            child: Stack(
              children: [
                // voice-glow along the bottom edge while Sora listens
                Positioned.fill(
                  child: IgnorePointer(
                    child: VoiceGlow(level: _micLevel, active: _talking),
                  ),
                ),
                _OrbWithText(
                  orb: VoiceRing(
                    state: switch (v?.listen) {
                      // the reply playing: speaking, not processing (its fast spin on top of the voice jittered)
                      _ when DateTime.now().difference(_spoke) < const Duration(milliseconds: 800) =>
                        VoiceRingState.speaking,
                      'awake' => VoiceRingState.listening,
                      // 'checking' (is it the wake word?) stays idle: every passing voice or noise
                      // flicked the ring into processing and back, a visible twitch
                      'busy' => VoiceRingState.processing,
                      _ => VoiceRingState.idle,
                    },
                    level: _voice,
                  ),
                  children: [
                    if (v != null && _showHeard) _Transcript(v.heard, v.heardId),
                    if (v != null && v.aiMissing.isNotEmpty)
                      Text('Asisten mati: isi ${v.aiMissing.join(', ')} di ${v.envPath}', textAlign: TextAlign.center),
                  ],
                ),
                if (v != null && v.notice.isNotEmpty)
                  Positioned(
                    top: 16,
                    left: 32,
                    right: 32,
                    child: Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: ListTile(
                        leading: const Icon(TablerIcons.alertCircle),
                        title: Text(v.notice),
                        trailing: IconButton(
                          icon: const Icon(TablerIcons.x),
                          onPressed: () => UiCommandClearNotice().sendSignalToRust(),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 32,
                  // 26, not 32: the 32 px switch makes this row taller than the 20 px icons on the right; this
                  // keeps the settings icon's centre on theirs (32 + 10 = 26 + 16)
                  bottom: 26,
                  child: Row(
                    spacing: 21,
                    children: [
                      // Bare 20 px icon like the device icons on the right: an IconButton's 40 px box and
                      // 8 px padding pushed it off their line.
                      Tooltip(
                        message: 'Pengaturan',
                        child: Semantics(
                          button: true,
                          label: 'Pengaturan',
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: () =>
                                  Navigator.push(context, MaterialPageRoute(builder: (_) => _Settings(initial: v))),
                              child: const Icon(TablerIcons.settings, size: 20),
                            ),
                          ),
                        ),
                      ),
                      const _ThemeSwitch(),
                    ],
                  ),
                ),
                Positioned(
                  right: 32,
                  bottom: 32,
                  child: Row(
                    spacing: 21,
                    children: [
                      _Device(icon: TablerIcons.deviceMobile, label: 'HP', on: v?.phoneLinked ?? false),
                      // This app is the desktop, so it's online whenever it's drawing.
                      const _Device(icon: TablerIcons.deviceDesktop, label: 'Komputer', on: true),
                      _Device(
                        icon: TablerIcons.eyeglass,
                        label: 'Kacamata',
                        on: v?.linkState == 'ok',
                        detail: v?.presenceRssi == null ? null : '${v!.presenceRssi!.round()} dBm',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The orb with its text below, centred as one group: when text appears it pushes the orb up, and the orb
/// glides back to dead centre when it goes (height animated, text cross-faded).
class _OrbWithText extends StatelessWidget {
  const _OrbWithText({required this.orb, required this.children});
  final Widget orb;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        orb,
        AnimatedSize(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 350,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: children.isEmpty
                  ? const SizedBox(key: ValueKey('none'), width: 350)
                  : Padding(
                      key: const ValueKey('text'),
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(spacing: 16, children: children),
                    ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// What speech-to-text hears, live while talking: plain text, 24 px, weight 500, centred, at most 350 px
/// wide. A new utterance pushes the previous one up and out (fade up); live partials of the same one
/// update in place.
class _Transcript extends StatelessWidget {
  const _Transcript(this.text, this.id);
  final String text;
  final int id;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 350),
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [...previous, ?current]),
      transitionBuilder: (child, anim) {
        // in from below; the outgoing one plays the animation in reverse, so it rises on its way out
        final incoming = child.key == ValueKey(id);
        final slide = Tween(begin: Offset(0, incoming ? 0.6 : -0.6), end: Offset.zero).animate(anim);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: Text(
        text,
        key: ValueKey(id),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
      ),
    ),
  );
}

/// Light/dark switch with the theme's icon (sun or moon) in its thumb.
class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: dark ? 'Mode gelap' : 'Mode terang',
      child: Switch(
        value: dark,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbIcon: WidgetStatePropertyAll(Icon(dark ? TablerIcons.moon : TablerIcons.sun)),
        onChanged: (on) => themeMode.value = on ? ThemeMode.dark : ThemeMode.light,
      ),
    );
  }
}

/// A light sweeping across the text, for "Sora is working on it" lines.
class _Shimmer extends StatefulWidget {
  const _Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = cs.onSurfaceVariant, light = cs.primary;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) {
          final t = _c.value * 2 - 0.5; // the highlight travels from just before the start to past the end
          return LinearGradient(
            colors: [base, light, base],
            stops: [(t - 0.25).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.25).clamp(0.0, 1.0)],
          ).createShader(bounds);
        },
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Replaces the OS title bar: drag anywhere on it to move, double-click to maximize.
class _TitleBar extends StatelessWidget {
  const _TitleBar();

  static Window? get _win => WindowManager.instance.getCurrent();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Row(
      children: [
        // Not const: the incremental compiler rejects DragToMoveArea's const constructor.
        Expanded(child: DragToMoveArea(child: const SizedBox.expand())),
        _WinButton(icon: TablerIcons.minus, tooltip: 'Minimize', onTap: () => _win?.minimize()),
        _WinButton(
          icon: TablerIcons.square,
          tooltip: 'Maximize',
          onTap: () => _win?.isMaximized == true ? _win?.unmaximize() : _win?.maximize(),
        ),
        _WinButton(icon: TablerIcons.x, tooltip: 'Tutup', onTap: () => _win?.close()),
      ],
    ),
  );
}

class _WinButton extends StatelessWidget {
  const _WinButton({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  // Never takes keyboard focus, like OS caption buttons: otherwise minimize stays highlighted after restore.
  Widget build(BuildContext context) => ExcludeFocus(
    child: IconButton(tooltip: tooltip, iconSize: 16, icon: Icon(icon), onPressed: onTap),
  );
}

/// Device icon: full opacity = connected, faded = not.
class _Device extends StatelessWidget {
  const _Device({required this.icon, required this.label, required this.on, this.detail});
  final IconData icon;
  final String label;
  final bool on;
  final String? detail;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label: ${on ? 'terhubung' : 'tidak terhubung'}${detail == null ? '' : ' ($detail)'}',
    child: AnimatedOpacity(
      opacity: on ? 1 : 0.3,
      duration: const Duration(milliseconds: 200),
      child: Icon(icon, size: 20),
    ),
  );
}

/// Settings page; frameless window, so it carries the title bar too. Follows the hub's live view.
class _Settings extends StatefulWidget {
  const _Settings({required this.initial});
  final UiView? initial;

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late UiView? _v = widget.initial;
  late final StreamSubscription _sub;
  String? _port;


  @override
  void initState() {
    super.initState();
      _sub = UiView.rustSignalStream.listen((p) => setState(() => _v = p.message));
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  Future<void> _wifiConnect(String ssid) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ssid),
        content: TextField(
          controller: pass,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (_) => Navigator.pop(c, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sambungkan')),
        ],
      ),
    );
    if (ok == true) UiCommandWifiConnect(ssid: ssid, password: pass.text).sendSignalToRust();
    pass.dispose();
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final port = _port ?? (v != null && v.port.isNotEmpty ? v.port : v?.ports.firstOrNull);
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _TitleBar(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              spacing: 8,
              children: [
                const BackButton(),
                Text('Pengaturan', style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
          ),
          if (v != null)
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
                children: [
                  _section('Kacamata', [
                    Text(v.linkText),
                    if (v.infoText.isNotEmpty) Text(v.infoText),
                    if (v.infoHint.isNotEmpty) Text(v.infoHint, style: small),
                    Text(v.presenceText),
                    if (v.presenceHint.isNotEmpty) Text(v.presenceHint, style: small),
                    if (v.corrupt > 0) Text('${v.corrupt} paket rusak', style: small),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DropdownButton<String>(
                          value: v.ports.contains(port) ? port : null,
                          hint: const Text('Port'),
                          items: [for (final p in v.ports) DropdownMenuItem(value: p, child: Text(p))],
                          onChanged: (p) => setState(() => _port = p),
                        ),
                        IconButton(
                          tooltip: 'Muat ulang port',
                          icon: const Icon(TablerIcons.refresh),
                          onPressed: () => UiCommandRefreshPorts().sendSignalToRust(),
                        ),
                        if (v.connected)
                          OutlinedButton(
                            onPressed: () => UiCommandDisconnect().sendSignalToRust(),
                            child: const Text('Putuskan'),
                          )
                        else
                          FilledButton(
                            onPressed: port == null ? null : () => UiCommandConnect(port: port).sendSignalToRust(),
                            child: const Text('Sambungkan'),
                          ),
                        OutlinedButton(
                          onPressed: () => UiCommandResetBoard().sendSignalToRust(),
                          child: const Text('Reset board'),
                        ),
                        OutlinedButton(
                          onPressed: () => UiCommandLook(secs: 10).sendSignalToRust(),
                          child: Text(v.camAwake ? 'Kamera aktif' : 'Nyalakan kamera 10 dtk'),
                        ),
                      ],
                    ),
                  ]),
                  _section('Asisten', [
                    if (v.aiMissing.isNotEmpty) Text('Belum aktif: isi ${v.aiMissing.join(', ')} di ${v.envPath}'),
                    if (v.wake.isNotEmpty) Text('Kata panggilan: ${v.wake}'),
                    if (v.providers.isNotEmpty) Text(v.providers),
                    if (v.costText.isNotEmpty) Text(v.costText),
                    if (v.standalone.isNotEmpty) Text('Mode mandiri kacamata: ${v.standalone}', style: small),
                    if (v.hasTts)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bacakan jawaban'),
                        value: v.speak,
                        onChanged: (on) => UiCommandSetSpeak(on: on).sendSignalToRust(),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => UiCommandReloadEnv().sendSignalToRust(),
                          child: const Text('Muat ulang .env'),
                        ),
                        OutlinedButton(
                          onPressed: () => UiCommandSendConfig().sendSignalToRust(),
                          child: const Text('Kirim config ke kacamata'),
                        ),
                      ],
                    ),
                  ]),
                  _section('Suara pemilik', [
                    if (v.voice < 0)
                      const Text('Belum direkam: menjawab siapa saja.')
                    else ...[
                      Text('Ambang kemiripan ${v.voice.toStringAsFixed(2)}'),
                      Slider(
                        value: v.voice.clamp(0.2, 0.8),
                        min: 0.2,
                        max: 0.8,
                        onChanged: (x) => UiCommandSetThreshold(value: x).sendSignalToRust(),
                      ),
                    ],
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: v.enrollStep > 0
                              ? null
                              : () {
                                  // Back to home, where the setup page takes over.
                                  UiCommandStartEnroll().sendSignalToRust();
                                  Navigator.pop(context);
                                },
                          child: Text(v.voice < 0 ? 'Rekam suara' : 'Rekam ulang'),
                        ),
                        if (v.voice >= 0)
                          OutlinedButton(
                            onPressed: () {
                              // Forgetting restarts the mandatory setup on the home page.
                              UiCommandForgetVoice().sendSignalToRust();
                              Navigator.pop(context);
                            },
                            child: const Text('Lupakan suara'),
                          ),
                      ],
                    ),
                  ]),
                  _section('WiFi kacamata', [
                    if (v.wifiText.isNotEmpty) Text(v.wifiText),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: v.wifiScanning ? null : () => UiCommandWifiScan().sendSignalToRust(),
                          child: Text(v.wifiScanning ? 'Memindai…' : 'Pindai WiFi'),
                        ),
                        OutlinedButton(
                          onPressed: () => UiCommandWifiDisconnect().sendSignalToRust(),
                          child: const Text('Putuskan WiFi'),
                        ),
                      ],
                    ),
                    for (final ap in v.aps)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(TablerIcons.wifi),
                        title: Text(ap.ssid.isEmpty ? '(tersembunyi)' : ap.ssid),
                        subtitle: Text('${ap.rssi} dBm · ch ${ap.channel} · ${ap.auth} · ${ap.bssid}'),
                        onTap: ap.ssid.isEmpty ? null : () => _wifiConnect(ap.ssid),
                      ),
                  ]),
                  _section('Bluetooth kacamata', [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Advertise'),
                      value: v.bleAdv,
                      onChanged: (on) => UiCommandBleAdvertise(on: on).sendSignalToRust(),
                    ),
                    OutlinedButton(
                      onPressed: v.bleScanning ? null : () => UiCommandBleScan().sendSignalToRust(),
                      child: Text(v.bleScanning ? 'Memindai…' : 'Pindai Bluetooth'),
                    ),
                    for (final d in v.ble)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(TablerIcons.bluetooth),
                        title: Text(d.name.isEmpty ? d.addr : d.name),
                        subtitle: Text('${d.addr} · ${d.rssi} dBm'),
                      ),
                  ]),
                  _section('Log', [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        v.log.join('\n'),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
