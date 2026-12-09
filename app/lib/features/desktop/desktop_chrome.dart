// The computer's window around the shared UI: our own frame (no OS title bar), the title bar, and the island —
// while Sora works and her window is out of focus, the window becomes a pill at the bottom of the screen.
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as na;
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:window_manager/window_manager.dart';

import 'package:sora/core/widgets/shimmer.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/l10n/native_text.dart';
import 'package:sora/ui/voice/island.dart';
import 'package:sora/ui/voice/voice_ring.dart';

class DesktopChrome extends StatefulWidget {
  const DesktopChrome({super.key, required this.engine, required this.child});
  final Engine engine;

  /// The app's navigator.
  final Widget child;

  @override
  State<DesktopChrome> createState() => _DesktopChromeState();
}

class _DesktopChromeState extends State<DesktopChrome> {
  // ---- island: while Sora is working on something and her window is out of focus, the window turns into a
  // pill at the bottom centre of the screen, above everything (see island.dart); once she's done it goes
  // back to how it was. The window is hidden while it changes size and place: a window moved while shown
  // kept its last frame (the pill in the wrong spot) until Flutter drew the next one (seen on screen). ----
  bool _island = false, _busy = false, _focused = true, _hiddenInTray = false, _wasHidden = false;
  na.Rectangle? _saved; // the full window, to come back to
  bool _wasMax = false, _wasMin = false;
  Timer? _calm; // Sora quiet for a moment: the island goes
  na.ListenerId? _winListener;
  na.TrayIcon? _tray;
  na.Menu? _trayMenu;
  na.MenuItem? _trayOpenItem, _trayQuitItem;
  na.Image? _trayImage;
  na.ListenerId? _trayListener, _openItemListener, _quitItemListener;

  static na.Window? get _win => WindowManager.instance.getCurrent();

  static Rect _rect(na.Rectangle r) => Rect.fromLTWH(r.x, r.y, r.width, r.height);

  /// Thinking, using a tool, listening after wake word, or her reply still playing.
  bool get _working =>
      widget.engine.working || widget.engine.addressed;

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
      _wasHidden = _hiddenInTray || !w.isVisible;
      if (_wasHidden) {
        _hiddenInTray = false;
        w.show();
      }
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
      if (_wasHidden) {
        _hiddenInTray = true;
        w.hide();
      } else {
        w.minimize();
        // The window manager iconifies ~50 ms later; showing it before that flashed the full window (measured).
        for (var i = 0; i < 120 && !w.isMinimized; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 8));
        }
      }
    }
    w.opacity = 1;
    if (focus) {
      _hiddenInTray = false;
      w.show();
      w.focus();
    }
    _busy = false;
    if (mounted) _syncIsland();
  }

  /// Every snapshot: the island follows what Sora does (its text and ring), and comes or goes.
  void _onEngine() {
    _syncIsland();
    if (_island && mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onEngine);
    _winListener = na.WindowManager.instance.addListener((e) {
      if (!mounted) return;
      if (e is na.WindowFocusedEvent) _focused = true;
      if (e is na.WindowBlurredEvent) _focused = false;
      if (e is na.WindowFocusedEvent || e is na.WindowBlurredEvent) _syncIsland();
    });
    _initTray();
  }

  void _initTray() {
    if (Platform.isAndroid || Platform.isIOS) return;
    try {
      final tray = na.TrayIcon.create();
      if (tray == null) return;
      tray.setTooltip('Sora');
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      for (final candidate in [
        '$exeDir${Platform.pathSeparator}data${Platform.pathSeparator}flutter_assets${Platform.pathSeparator}assets${Platform.pathSeparator}referral.png',
        'windows${Platform.pathSeparator}runner${Platform.pathSeparator}resources${Platform.pathSeparator}app_icon.ico',
      ]) {
        if (File(candidate).existsSync()) {
          _trayImage = na.Image.fromFile(candidate);
          if (_trayImage != null) tray.icon = _trayImage;
          break;
        }
      }
      final menu = na.Menu.create();
      final openItem = na.MenuItem.createWithLabelAndType('Buka Sora', na.MenuItemType.normal);
      final quitItem = na.MenuItem.createWithLabelAndType('Keluar dari Sora', na.MenuItemType.normal);
      if (menu != null) {
        if (openItem != null) {
          _openItemListener = openItem.addListener((e) {
            if (e is na.MenuItemClickedEvent) _restoreFromTray();
          });
          menu.addItem(openItem);
        }
        if (quitItem != null) {
          _quitItemListener = quitItem.addListener((e) {
            if (e is na.MenuItemClickedEvent) _quitApp();
          });
          menu.addItem(quitItem);
        }
        tray.setContextMenu(menu);
      }
      _trayListener = tray.addListener((e) {
        if (e is na.TrayIconClickedEvent || e is na.TrayIconDoubleClickedEvent) {
          _restoreFromTray();
        }
      });
      tray.setVisible(true);
      _tray = tray;
      _trayMenu = menu;
      _trayOpenItem = openItem;
      _trayQuitItem = quitItem;
    } catch (_) {}
  }

  void _hideToTray() {
    final w = _win;
    if (w == null) return;
    _hiddenInTray = true;
    _focused = false;
    w.hide();
  }

  void _restoreFromTray() {
    final w = _win;
    if (w == null) return;
    _hiddenInTray = false;
    _focused = true;
    w.show();
    if (w.isMinimized) w.restore();
    w.focus();
  }

  void _quitApp() {
    _disposeTray();
    _win?.close();
  }

  void _disposeTray() {
    if (_trayListener != null) _tray?.removeListener(_trayListener!);
    if (_openItemListener != null) _trayOpenItem?.removeListener(_openItemListener!);
    if (_quitItemListener != null) _trayQuitItem?.removeListener(_quitItemListener!);
    _trayListener = null;
    _openItemListener = null;
    _quitItemListener = null;
    _tray?.setVisible(false);
    _tray?.dispose();
    _tray = null;
    _trayMenu?.dispose();
    _trayMenu = null;
    _trayOpenItem?.dispose();
    _trayOpenItem = null;
    _trayQuitItem?.dispose();
    _trayQuitItem = null;
    _trayImage?.dispose();
    _trayImage = null;
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngine);
    _calm?.cancel();
    if (_winListener != null) na.WindowManager.instance.removeListener(_winListener!);
    _disposeTray();
    super.dispose();
  }

  /// The chip: the orb, and next to it what's going on: what the user says while Sora listens, her reply
  /// while she speaks, what she's doing (shimmering) while she works, her last reply when idle.
  Widget _islandContent(BuildContext context) {
    final v = widget.engine.view;
    final speaking = widget.engine.speaking;
    final listening = v?.listen == 'awake';
    final busy = v?.listen == 'busy' && !speaking;
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.25);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (String text, bool shimmer, Color? color) = v == null
        ? ('', false, null)
        : listening && widget.engine.showHeard && v.heard.isNotEmpty
        ? (v.heard, false, null)
        : listening
        ? (context.l10n.shellListening, true, null)
        : speaking && v.reply.isNotEmpty
        ? (v.reply, false, null)
        : busy
        ? (v.activity.isNotEmpty ? _capitalize(nativeText(context.l10n, v.activity)) : context.l10n.shellThinking, true, null)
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
            level: widget.engine.voiceLevel,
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
    if (shimmer) label = Shimmer(key: ValueKey('shimmer $text'), child: label);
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

  @override
  Widget build(BuildContext context) {
    engineTexts = context.l10n; // the engine's own texts (notifications, status lines) follow this language too
    final t = Theme.of(context);
    final cs = t.colorScheme;
    // Our own frame (window_manager's VirtualWindowFrame paints a BoxShadow under the whole window, which showed
    // as a grey box around the island). The frame draws its 1 px border in dividerColor, a bright line on the dark
    // theme: transparent there. Same widgets in both modes, so the app below is never remounted.
    return DragToResizeArea(
      enableResizeEdges: _island ? const [] : null,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: _island || t.brightness == Brightness.dark ? Colors.transparent : t.dividerColor),
          borderRadius: BorderRadius.circular(_island ? 0 : 6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_island ? 0 : 6),
          child: LayoutBuilder(
            builder: (context, box) => Stack(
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
                      child: Material(
                        color: t.scaffoldBackgroundColor,
                        // its own Overlay: the title bar sits above the navigator's, and its tooltips need one
                        child: Overlay(
                          initialEntries: [
                            OverlayEntry(
                              builder: (_) => Column(
                                children: [
                                  _TitleBar(onClose: _hideToTray),
                                  if (widget.engine case final DesktopEngine e) _MicOffer(engine: e),
                                  Expanded(child: widget.child),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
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
            ),
          ),
        ),
      ),
    );
  }
}

/// Above every page (onboarding too): the mic Sora listens on hears nothing, so she offers the one that does.
class _MicOffer extends StatelessWidget {
  const _MicOffer({required this.engine});
  final DesktopEngine engine;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: engine,
    builder: (context, _) {
      final o = engine.micOffer;
      if (o == null) return const SizedBox.shrink();
      final t = Theme.of(context);
      return Material(
        color: t.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(TablerIcons.microphoneOff, size: 20, color: t.colorScheme.onSecondaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.shellMicOffer(o.dead, o.offer),
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSecondaryContainer),
                ),
              ),
              TextButton(onPressed: engine.keepMic, child: Text(context.l10n.shellMicKeep)),
              FilledButton(onPressed: () => engine.useMic(o.offer), child: Text(context.l10n.shellMicUse)),
            ],
          ),
        ),
      );
    },
  );
}

/// Replaces the OS title bar: drag anywhere on it to move, double-click to maximize.
class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.onClose});
  final VoidCallback onClose;

  static Window? get _win => WindowManager.instance.getCurrent();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Row(
      children: [
        // Not const: the incremental compiler rejects DragToMoveArea's const constructor.
        Expanded(child: DragToMoveArea(child: const SizedBox.expand())),
        _WinButton(icon: TablerIcons.minus, tooltip: context.l10n.shellWindowMinimize, onTap: () => _win?.minimize()),
        _WinButton(
          icon: TablerIcons.square,
          tooltip: context.l10n.shellWindowMaximize,
          onTap: () => _win?.isMaximized == true ? _win?.unmaximize() : _win?.maximize(),
        ),
        _WinButton(icon: TablerIcons.x, tooltip: context.l10n.shellWindowClose, onTap: onClose),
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
    // a fixed square: outside the navigator's pages the button took the Row's unbounded width (measured 100000 px)
    child: SizedBox.square(
      dimension: 40,
      child: IconButton(tooltip: tooltip, iconSize: 16, icon: Icon(icon), onPressed: onTap),
    ),
  );
}

