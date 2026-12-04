// Settings, the same page on every device: grouped rows (account, assistant, owner's voice, devices, look), then a
// Developer tools switch that reveals the technical details for a phone or computer.
import 'dart:async';
import '../../../core/platform.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/app_cubit.dart';
import '../../../app/locale_cubit.dart';
import '../../../app/theme_cubit.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../memory/data/memory_repository.dart';
import '../../assistant/engine/assistant_role.dart';
import '../../auth/view/widgets/avatar.dart';
import '../../subscription/view/model_row.dart';
import '../../subscription/view/plan_row.dart';
import '../../subscription/view/usage_row.dart';
import 'widgets/memory_switch_tile.dart';
import 'package:sora/core/widgets/edge_fade.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _devKey = 'developer_tools';
  bool _dev = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDev());
  }

  Future<void> _loadDev() async {
    final on = (await SharedPreferences.getInstance()).getBool(_devKey) ?? false;
    if (mounted) setState(() => _dev = on);
  }

  /// Saved at once; the sections below follow the switch without a restart.
  Future<void> _setDev(bool on) async {
    setState(() => _dev = on);
    await (await SharedPreferences.getInstance()).setBool(_devKey, on);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final profile = context.select((AppCubit c) => c.state.profile);
    return Scaffold(
      appBar: FadeAppBar(title: Text(context.l10n.settingsTitle)),
      body: BlocBuilder<EngineCubit, EngineState>(
        builder: (context, st) {
          final engine = context.read<EngineCubit>().engine;
          final v = st.view;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                _Group(
                  children: [
                    ListTile(
                      leading: Avatar(profile, radius: 20),
                      title: Text(profile?.name ?? context.l10n.settingsProfileFallback),
                      subtitle: profile == null ? null : Text(profile.email),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/profile'),
                    ),
                    const PlanRow(),
                    const UsageRow(),
                    const ModelRow(),
                    ListTile(
                      leading: const Icon(TablerIcons.archive),
                      title: Text(context.l10n.chatSessionArchive),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => WindowSize.of(context) == WindowSize.expanded
                          ? context.go('/archive')
                          : context.push('/archive'),
                    ),
                  ],
                ),
                _Group(
                  children: [
                    if (isAndroid) const _DefaultAssistantRow(),
                    if (v != null && v.hasTts)
                      SwitchListTile(
                        secondary: const Icon(TablerIcons.volume),
                        title: Text(context.l10n.settingsSpeakReplies),
                        subtitle: Text(context.l10n.settingsSpeakRepliesSubtitle),
                        value: v.speak,
                        onChanged: engine.setSpeak,
                      ),
                    if (v != null && v.wake.isNotEmpty)
                      ListTile(
                        leading: const Icon(TablerIcons.microphone),
                        title: Text(context.l10n.settingsWakeWord),
                        subtitle: Text(v.wake),
                      ),
                  ],
                ),
                if (v != null)
                  _Group(
                    children: [
                      ListTile(
                        leading: const Icon(TablerIcons.userCheck),
                        title: Text(
                          v.voice < 0 ? context.l10n.settingsVoiceMissing : context.l10n.settingsVoiceRecorded,
                        ),
                        subtitle: Text(
                          v.voice < 0 ? context.l10n.settingsVoiceMissingWhy : context.l10n.settingsVoiceRecordedWhy,
                        ),
                      ),
                      ListTile(
                        leading: const Icon(TablerIcons.recordMail),
                        title: Text(
                          v.voice < 0 ? context.l10n.settingsVoiceRecord : context.l10n.settingsVoiceRerecord,
                        ),
                        enabled: v.enrollStep == 0 && v.aiMissing.isEmpty,
                        onTap: () async {
                          // recording needs the mic: asked for now, not before
                          if (!await engine.ensureMic() || !context.mounted) return;
                          // back to home, where the setup page takes over
                          engine.startEnroll();
                          context.canPop() ? context.pop() : context.go('/');
                        },
                      ),
                      if (v.voice >= 0)
                        ListTile(
                          leading: Icon(TablerIcons.trash, color: t.colorScheme.error),
                          title: Text(context.l10n.settingsVoiceForget, style: TextStyle(color: t.colorScheme.error)),
                          onTap: () => _forget(context, engine.forgetVoice),
                        ),
                    ],
                  ),
                _Group(
                  children: [
                    MemorySwitchTile(repo: context.read<MemoryRepository>()),
                    ListTile(
                      leading: const Icon(TablerIcons.bulb),
                      title: Text(context.l10n.memoryFactsTitle),
                      subtitle: Text(context.l10n.memoryFactsSubtitle),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/memory'),
                    ),
                    ListTile(
                      leading: const Icon(TablerIcons.message),
                      title: Text(context.l10n.instructionsTitle),
                      subtitle: Text(context.l10n.instructionsSubtitle),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/instructions'),
                    ),
                  ],
                ),
                _Group(
                  children: [
                    ListTile(
                      leading: const Icon(TablerIcons.key),
                      title: Text(context.l10n.byokTitle),
                      subtitle: Text(context.l10n.byokSettingsSubtitle),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/keys'),
                    ),
                  ],
                ),
                _Group(
                  children: [
                    ListTile(
                      leading: const Icon(TablerIcons.shieldCheck),
                      title: Text(context.l10n.settingsDevicesPermissions),
                      subtitle: Text(context.l10n.settingsDevicesPermissionsSubtitle),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/permissions'),
                    ),
                    // only a phone scans a computer's QR
                    if (isAndroid)
                      ListTile(
                        leading: const Icon(TablerIcons.deviceDesktop),
                        title: Text(context.l10n.settingsLinkComputer),
                        subtitle: Text(context.l10n.settingsLinkComputerSubtitle),
                        trailing: const Icon(TablerIcons.chevronRight),
                        onTap: () => context.push('/link-computer'),
                      ),
                  ],
                ),
                _Group(children: const [_ThemeRow(), LanguageRow()]),
                _Group(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(TablerIcons.terminal2),
                      title: Text(context.l10n.settingsDeveloperTools),
                      subtitle: Text(context.l10n.settingsDeveloperToolsSubtitle),
                      value: _dev,
                      onChanged: (on) => unawaited(_setDev(on)),
                    ),
                  ],
                ),
                if (_dev && v != null && v.aiMissing.isNotEmpty)
                  _Group(
                    children: [
                      ListTile(leading: const Icon(TablerIcons.alertCircle), title: Text(v.aiHint)),
                    ],
                  ),
                if (_dev)
                  for (final s in engine.extraSettings)
                    _Group(
                      children: [Padding(padding: const EdgeInsets.all(16), child: s.build(context))],
                    ),
                if (_dev && v != null)
                  _Group(
                    children: [
                      ExpansionTile(
                        leading: const Icon(TablerIcons.adjustmentsHorizontal),
                        title: Text(context.l10n.settingsAdvanced),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (v.providers.isNotEmpty) Text(v.providers, style: t.textTheme.bodySmall),
                          if (v.voice >= 0) ...[
                            const SizedBox(height: 12),
                            Text(context.l10n.settingsVoiceThreshold(v.voice), style: t.textTheme.bodySmall),
                            Slider(value: v.voice.clamp(0.2, 0.8), min: 0.2, max: 0.8, onChanged: engine.setThreshold),
                          ],
                          const SizedBox(height: 8),
                          Text(context.l10n.settingsLog, style: t.textTheme.labelMedium),
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            constraints: const BoxConstraints(maxHeight: 320),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: t.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: SingleChildScrollView(
                              reverse: true,
                              child: SelectableText(
                                v.log.join('\n'),
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    context.l10n.settingsFooter,
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Forgetting the voice restarts the mandatory setup on the home page: asked first.
  static Future<void> _forget(BuildContext context, VoidCallback forget) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.l10n.settingsForgetTitle),
        content: Text(c.l10n.settingsForgetBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.l10n.settingsCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.l10n.settingsForgetConfirm)),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      forget();
      context.canPop() ? context.pop() : context.go('/');
    }
  }
}

/// A group of rows on one rounded surface.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: t.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor),
                  c,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Light, dark or the system's.
class _ThemeRow extends StatelessWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<ThemeCubit>().state;
    // under the title, not beside it: three labels in a trailing slot overflow a 360 dp phone at large text
    return ListTile(
      leading: const Icon(TablerIcons.palette),
      title: Text(context.l10n.settingsTheme),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          segments: [
            ButtonSegment(value: ThemeMode.system, label: Text(context.l10n.settingsThemeSystem)),
            ButtonSegment(value: ThemeMode.light, label: Text(context.l10n.settingsThemeLight)),
            ButtonSegment(value: ThemeMode.dark, label: Text(context.l10n.settingsThemeDark)),
          ],
          selected: {mode},
          onSelectionChanged: (s) => context.read<ThemeCubit>().set(s.first),
        ),
      ),
    );
  }
}

/// The app's language: the device's (default) or one of [appLanguages], picked in a sheet; applies at once.
class LanguageRow extends StatelessWidget {
  const LanguageRow({super.key});

  @override
  Widget build(BuildContext context) {
    final picked = context.watch<LocaleCubit>().state;
    final now = appLanguages[Localizations.localeOf(context).languageCode] ?? appLanguages['en']!;
    return ListTile(
      leading: const Icon(TablerIcons.language),
      title: Text(context.l10n.languageTitle),
      subtitle: Text(picked == null ? context.l10n.languageDevice : now),
      trailing: const Icon(TablerIcons.chevronRight),
      onTap: () => showAdaptiveSheet<void>(
        context,
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(sheet.l10n.languageTitle, style: Theme.of(sheet).textTheme.titleMedium),
              ),
              _LanguageOption(
                label: sheet.l10n.languageDevice,
                subtitle: sheet.l10n.languageDeviceSubtitle(now),
                selected: picked == null,
                onTap: () => _pick(sheet, null),
              ),
              for (final MapEntry(key: code, value: name) in appLanguages.entries)
                _LanguageOption(label: name, selected: picked?.languageCode == code, onTap: () => _pick(sheet, code)),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  static void _pick(BuildContext sheet, String? code) {
    sheet.read<LocaleCubit>().set(code);
    Navigator.of(sheet).pop();
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({required this.label, this.subtitle, required this.selected, required this.onTap});
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: selected ? Icon(TablerIcons.check, color: Theme.of(context).colorScheme.primary) : null,
    selected: selected,
    onTap: onTap,
  );
}

/// "Jadikan Sora asisten default": the system page where the user picks Sora; it shows whether Sora already is.
class _DefaultAssistantRow extends StatefulWidget {
  const _DefaultAssistantRow();

  @override
  State<_DefaultAssistantRow> createState() => _DefaultAssistantRowState();
}

class _DefaultAssistantRowState extends State<_DefaultAssistantRow> {
  bool? _held;
  // back from the system page: read it again
  late final _life = AppLifecycleListener(onResume: _check);

  @override
  void initState() {
    super.initState();
    _life;
    _check();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final held = await isDefaultAssistant();
    if (mounted) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(TablerIcons.sparkles),
    title: Text(context.l10n.settingsDefaultAssistant),
    // the onboarding's own explanation, which no longer has a step of its own
    subtitle: Text(_held == true ? context.l10n.settingsDefaultAssistantOn : context.l10n.onboardingAssistantBody),
    trailing: _held == true
        ? Icon(TablerIcons.circleCheckFilled, color: Theme.of(context).colorScheme.primary)
        : const Icon(TablerIcons.chevronRight),
    onTap: openAssistantSettings,
  );
}
