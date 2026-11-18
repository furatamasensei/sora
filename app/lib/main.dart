// Yui companion: keeps this phone linked to the glasses over Bluetooth and lends them the phone's
// abilities (messages, calls, calendar, music, navigation, GPS). The glasses work without it; with it
// they can do more. Runs as a foreground service so it keeps working with the screen off.
// On a computer the same app is the hub instead (desktop.dart, Rust in native/hub).
import 'package:rinf/rinf.dart';

import 'src/bindings/bindings.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'desktop.dart';
import 'phone.dart';

import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  await initializeRust(assignRustSignal);
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
  if (!Platform.isAndroid) {
    // Our own title bar (desktop.dart) replaces the OS one.
    WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
  }
  _loadTheme();
  runApp(const YuiApp());
}

/// Follows the system until switched from the bottom bar; the choice is kept in ~/esp32-checker/theme like the
/// hub's files.
final themeMode = ValueNotifier(ThemeMode.system);
final _themeFile = File('${Platform.environment['HOME'] ?? '.'}/esp32-checker/theme');

void _loadTheme() {
  try {
    themeMode.value = ThemeMode.values.byName(_themeFile.readAsStringSync().trim());
  } catch (_) {} // no file yet (or unreadable): the system's
  themeMode.addListener(() {
    try {
      _themeFile.parent.createSync(recursive: true);
      _themeFile.writeAsStringSync(themeMode.value.name);
    } catch (_) {}
  });
}

/// The desktop UI is shrunk into its island pill (no window frame then: the pill draws its own shape).
final islandMode = ValueNotifier(false);

class YuiApp extends StatelessWidget {
  const YuiApp({super.key});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder(valueListenable: themeMode, builder: (context, mode, _) => _app(mode));

  Widget _app(ThemeMode mode) => MaterialApp(
    title: 'Fenan',
    debugShowCheckedModeBanner: false,
    themeMode: mode,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF8E7CC3), fontFamily: 'Inter'),
    // AMOLED black background; raised surfaces (drawer, cards) keep the scheme's dark greys to stand apart
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF8E7CC3),
        brightness: Brightness.dark,
      ).copyWith(surface: Colors.black),
      scaffoldBackgroundColor: Colors.black,
      fontFamily: 'Inter',
    ),
    // Phone = companion lending its tools to the glasses; computer = the hub with the voice chat.
    // Frameless window: draws the border/shadow and native resize edges (Linux) the OS frame gave.
    builder: Platform.isAndroid
        ? null
        : (context, child) {
            // The frame draws its 1 px border in dividerColor, a bright line on the dark theme: transparent
            // there, for the frame only (the app below keeps its own theme).
            final t = Theme.of(context);
            // Our own frame (window_manager's VirtualWindowFrame paints a BoxShadow under the whole window,
            // which showed as a grey box around the island). Same widgets in both modes, so the app below is
            // never remounted: the island just drops the border and the resize edges.
            return ValueListenableBuilder(
              valueListenable: islandMode,
              builder: (context, island, _) => DragToResizeArea(
                enableResizeEdges: island ? const [] : null,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: island || t.brightness == Brightness.dark ? Colors.transparent : t.dividerColor,
                    ),
                    borderRadius: BorderRadius.circular(island ? 0 : 6),
                  ),
                  child: ClipRRect(borderRadius: BorderRadius.circular(island ? 0 : 6), child: child!),
                ),
              ),
            );
          },
    home: Platform.isAndroid ? const PhoneHome() : const DesktopHome(),
  );
}
