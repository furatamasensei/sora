// The full-screen explanation before the phone's own permission dialog: Sora says why, in the onboarding's own frame,
// with "Allow" and "Not now". One page can name two keys (a call needs the phone and the contacts).
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'onboarding_frame.dart';

/// [keys] are capability keys (capability.dart); pops true once every one of them is granted.
class PermissionPage extends StatefulWidget {
  const PermissionPage({super.key, required this.keys});

  final List<String> keys;

  @override
  State<PermissionPage> createState() => _PermissionPageState();
}

class _PermissionPageState extends State<PermissionPage> {
  late final Engine _engine = context.read<EngineCubit>().engine;
  DateTime _talkingUntil = DateTime(0);
  bool _asksSettings = false; // the OS will not show its dialog again: the phone's settings do it
  late final AppLifecycleListener _life;
  bool _closed = false;

  /// Closing the system dialog resumes the app too: [_onResume] and [_allow] may both answer, only the first pops.
  void _close(bool granted) {
    if (_closed || !mounted) return;
    _closed = true;
    context.pop(granted);
  }

  @override
  void initState() {
    super.initState();
    // back from the phone's settings: the permission granted there moves the action on by itself
    _life = AppLifecycleListener(onResume: _onResume);
    _engine.addListener(_onView);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _say();
    });
  }

  void _onView() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _engine.removeListener(_onView);
    _life.dispose();
    super.dispose();
  }

  /// The clip of the first key (the one the orb takes the shape of); a key without a clip (Kalender) shows text only.
  Future<void> _say() async {
    final key = widget.keys.firstOrNull;
    final clip = key == null ? null : permissionClip[key];
    if (clip == null) return;
    final played = await playOnboardingClip(_engine, Localizations.localeOf(context).languageCode, clip);
    if (played > Duration.zero && mounted) _talkingUntil = DateTime.now().add(played);
  }

  bool get _granted => widget.keys.every((k) => _engine.permissions[capabilityKey(k)] == true);

  /// Back from the phone's settings: granted there meanwhile, the action continues by itself.
  Future<void> _onResume() async {
    await _engine.refreshPermissions();
    if (!mounted) return;
    if (_granted) return _close(true);
    setState(() {});
  }

  Future<void> _allow() async {
    if (_asksSettings) {
      await openAppSettings();
      return;
    }
    for (final k in widget.keys) {
      await _engine.grant(k);
    }
    if (!mounted) return;
    if (_granted) return _close(true);
    // refused for good: the system dialog never appears again, so send them where it can be changed
    for (final k in widget.keys) {
      if (await _engine.deniedForGood(k)) {
        if (mounted) setState(() => _asksSettings = true);
        return;
      }
    }
    _close(false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    Text body(String s) => Text(s, textAlign: TextAlign.center, style: t.bodyLarge);
    final names = widget.keys.map(capabilityLabel).join(', ');
    final why = [for (final k in widget.keys) capabilityWhy[k] ?? ''].where((s) => s.isNotEmpty).join('\n');
    return OnboardingFrame(
      pageKey: 'permission',
      shape: widget.keys.firstOrNull == null ? null : permissionClip[widget.keys.first],
      speaking: (_engine.view?.speakLevel ?? 0) > 0.02,
      talking: () => DateTime.now().isBefore(_talkingUntil),
      body: onboardingPage(
        t,
        title: l.permissionPageTitle(names),
        body: Column(
          spacing: 12,
          children: [
            if (why.isNotEmpty) body(why),
            body(l.permissionPageBody),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _allow,
              child: Text(_asksSettings ? l.onboardingOpenSettings : l.permissionsAllow),
            ),
          ),
          TextButton(onPressed: () => _close(false), child: Text(l.permissionNotNow)),
        ],
      ),
    );
  }
}
