// Every user runs the newest version Play has (docs/superpowers/specs/2026-12-02-in-app-update-design.md): checked on
// start and on every return to the foreground; until it is installed the app stays behind a page that starts it again.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'app_updater.dart';

class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.updater, required this.child});
  final AppUpdater updater;
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  late final AppLifecycleListener _life;
  bool _busy = false, _blocked = false;

  /// Play's update screen just closed unfinished: the resume it leaves behind would open it again at once, so the
  /// page shows instead.
  bool _skipResume = false;

  @override
  void initState() {
    super.initState();
    // registered before the router's (this widget is above it): back is answered here first
    WidgetsBinding.instance.addObserver(this);
    _life = AppLifecycleListener(
      onResume: () {
        if (_skipResume) {
          _skipResume = false;
        } else {
          unawaited(_check());
        }
      },
    );
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _life.dispose();
    super.dispose();
  }

  /// Back does nothing behind the update page (it would move the hidden app or close it).
  @override
  Future<bool> didPopRoute() async => _blocked;

  Future<void> _check() async {
    if (_busy) return; // Play's update is already up, or still being asked
    _busy = true;
    try {
      bool newer;
      try {
        // Play sometimes never answers: give up, so the next resume asks again
        newer = await widget.updater.available().timeout(
          const Duration(seconds: 30),
        );
      } catch (_) {
        newer = false; // Play can't be asked (offline, not installed from Play): nobody is blocked
      }
      if (mounted) setState(() => _blocked = newer);
      if (newer) await _update();
    } finally {
      _busy = false;
    }
  }

  Future<void> _update() async {
    final done = await widget.updater.update();
    _skipResume = !done;
    if (mounted) setState(() => _blocked = !done);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Stack(
      children: [
        // hidden from screen readers while the page covers it; the same tree either way keeps its state
        ExcludeSemantics(excluding: _blocked, child: widget.child),
        if (_blocked)
          Positioned.fill(
            child: Material(
              color: t.colorScheme.surface,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 12,
                    children: [
                      Text(
                        context.l10n.updateTitle,
                        style: t.textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        context.l10n.updateBody,
                        style: t.textTheme.bodyLarge?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy ? null : () => unawaited(_check()),
                        child: Text(context.l10n.updateButton),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
