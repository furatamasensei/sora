// Debug builds only: every debugPrint line (the engine's 🔎 trace, Sora's log, errors) in a floating panel under
// the app bar, so the owner sees what the app is doing on the phone itself.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// The last lines printed, newest last.
final debugLines = ValueNotifier<List<String>>(const []);

/// Routes debugPrint into [debugLines] as well as the console; call once at startup.
void captureDebugPrint() {
  if (!kDebugMode) return;
  final console = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) {
      final t = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final lines = [...debugLines.value, '${two(t.minute)}:${two(t.second)} $message'];
      debugLines.value = lines.length > 300 ? lines.sublist(lines.length - 300) : lines;
    }
    console(message, wrapWidth: wrapWidth);
  };
}

/// Wraps the app with the panel (a pill when collapsed); returns [child] unchanged outside debug builds.
class DebugPanel extends StatefulWidget {
  const DebugPanel({super.key, required this.child});

  final Widget child;

  @override
  State<DebugPanel> createState() => _DebugPanelState();
}

class _DebugPanelState extends State<DebugPanel> {
  bool _open = false;
  bool _traceOnly = false;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return widget.child;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 4;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: top,
          right: 8,
          left: _open ? 8 : null,
          child: Material(
            color: Colors.black.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: _open ? _panel(context) : _pill(),
          ),
        ),
      ],
    );
  }

  Widget _pill() => InkWell(
    onTap: () => setState(() => _open = true),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text(
        'log',
        style: TextStyle(color: Colors.greenAccent, fontSize: 12, fontFamily: 'monospace'),
      ),
    ),
  );

  Widget _panel(BuildContext context) {
    const style = TextStyle(color: Colors.white, fontSize: 10.5, fontFamily: 'monospace', height: 1.25);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.35,
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 10),
              const Text('debug log', style: TextStyle(color: Colors.greenAccent, fontSize: 12)),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _traceOnly = !_traceOnly),
                child: Text(_traceOnly ? '🔎 saja' : 'semua', style: const TextStyle(fontSize: 12)),
              ),
              IconButton(
                tooltip: 'Salin',
                icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                onPressed: () => Clipboard.setData(ClipboardData(text: debugLines.value.join('\n'))),
              ),
              IconButton(
                tooltip: 'Hapus',
                icon: const Icon(Icons.delete_outline, size: 16, color: Colors.white70),
                onPressed: () => debugLines.value = const [],
              ),
              IconButton(
                tooltip: 'Tutup',
                icon: const Icon(Icons.close, size: 16, color: Colors.white70),
                onPressed: () => setState(() => _open = false),
              ),
            ],
          ),
          Expanded(
            child: ValueListenableBuilder<List<String>>(
              valueListenable: debugLines,
              builder: (_, all, _) {
                final lines = _traceOnly ? all.where((l) => l.contains('🔎')).toList() : all;
                // reversed: the newest line stays at the bottom without scrolling
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  itemCount: lines.length,
                  itemBuilder: (_, i) => Text(lines[lines.length - 1 - i], style: style),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
