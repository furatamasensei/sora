// Settings, the same page on every device: grouped rows (account, assistant, owner's voice, devices, look), the
// platform's own sections, then the advanced details folded away.
import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/app_cubit.dart';
import '../../../app/locale_cubit.dart';
import '../../../app/theme_cubit.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../assistant/engine/assist_bridge.dart';
import '../../auth/view/widgets/avatar.dart';
import '../../subscription/view/usage_row.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final profile = context.select((AppCubit c) => c.state.profile);
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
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
                      title: Text(profile?.name ?? 'Profil'),
                      subtitle: profile == null ? null : Text(profile.email),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/profile'),
                    ),
                    const UsageRow(),
                  ],
                ),
                _Group(
                  title: 'Asisten',
                  children: [
                    if (Platform.isAndroid) const _DefaultAssistantRow(),
                    if (v != null && v.hasTts)
                      SwitchListTile(
                        secondary: const Icon(TablerIcons.volume),
                        title: const Text('Bacakan jawaban'),
                        subtitle: const Text('Sora menjawab dengan suara'),
                        value: v.speak,
                        onChanged: engine.setSpeak,
                      ),
                    if (v != null && v.wake.isNotEmpty)
                      ListTile(
                        leading: const Icon(TablerIcons.microphone),
                        title: const Text('Kata panggilan'),
                        subtitle: Text(v.wake),
                      ),
                    if (v != null && v.aiMissing.isNotEmpty)
                      ListTile(leading: const Icon(TablerIcons.alertCircle), title: Text(v.aiHint)),
                  ],
                ),
                if (v != null)
                  _Group(
                    title: 'Suara pemilik',
                    children: [
                      ListTile(
                        leading: const Icon(TablerIcons.userCheck),
                        title: Text(v.voice < 0 ? 'Belum direkam' : 'Sudah direkam'),
                        subtitle: Text(
                          v.voice < 0
                              ? 'Sora menjawab siapa saja. Rekam suaramu supaya hanya kamu yang bisa memerintah.'
                              : 'Hanya suaramu yang bisa memerintah dan memotong Sora.',
                        ),
                      ),
                      ListTile(
                        leading: const Icon(TablerIcons.recordMail),
                        title: Text(v.voice < 0 ? 'Rekam suara' : 'Rekam ulang'),
                        enabled: v.enrollStep == 0 && v.aiMissing.isEmpty,
                        onTap: () {
                          // back to home, where the setup page takes over
                          engine.startEnroll();
                          context.pop();
                        },
                      ),
                      if (v.voice >= 0)
                        ListTile(
                          leading: Icon(TablerIcons.trash, color: t.colorScheme.error),
                          title: Text('Lupakan suara', style: TextStyle(color: t.colorScheme.error)),
                          onTap: () => _forget(context, engine.forgetVoice),
                        ),
                    ],
                  ),
                _Group(
                  title: 'Perangkat',
                  children: [
                    ListTile(
                      leading: const Icon(TablerIcons.shieldCheck),
                      title: const Text('Perangkat & izin'),
                      subtitle: const Text('Mikrofon, kamera, notifikasi, dan lainnya'),
                      trailing: const Icon(TablerIcons.chevronRight),
                      onTap: () => context.push('/permissions'),
                    ),
                    // only a phone scans a computer's QR
                    if (Platform.isAndroid)
                      ListTile(
                        leading: const Icon(TablerIcons.deviceDesktop),
                        title: const Text('Tautkan komputer'),
                        subtitle: const Text('Pakai Sora di laptop dengan akun ini'),
                        trailing: const Icon(TablerIcons.chevronRight),
                        onTap: () => context.push('/link-computer'),
                      ),
                  ],
                ),
                const _Group(title: 'Tampilan', children: [_ThemeRow(), LanguageRow()]),
                for (final s in engine.extraSettings)
                  _Group(
                    title: s.title,
                    children: [Padding(padding: const EdgeInsets.all(16), child: s.build(context))],
                  ),
                if (v != null)
                  _Group(
                    children: [
                      ExpansionTile(
                        leading: const Icon(TablerIcons.adjustmentsHorizontal),
                        title: const Text('Lanjutan'),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (v.providers.isNotEmpty) Text(v.providers, style: t.textTheme.bodySmall),
                          if (v.voice >= 0) ...[
                            const SizedBox(height: 12),
                            Text('Ambang kemiripan suara: ${v.voice.toStringAsFixed(2)}', style: t.textTheme.bodySmall),
                            Slider(value: v.voice.clamp(0.2, 0.8), min: 0.2, max: 0.8, onChanged: engine.setThreshold),
                          ],
                          const SizedBox(height: 8),
                          Text('Log', style: t.textTheme.labelMedium),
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
                    'Sora oleh Atomik Labs',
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
        title: const Text('Lupakan suaramu?'),
        content: const Text('Sora akan memintamu merekam suara lagi sebelum bisa dipakai.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lupakan')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      forget();
      context.pop();
    }
  }
}

/// A titled group of rows on one rounded surface.
class _Group extends StatelessWidget {
  const _Group({this.title, required this.children});
  final String? title;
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
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(title!, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
            ),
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
    return ListTile(
      leading: const Icon(TablerIcons.palette),
      title: const Text('Tema'),
      trailing: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('Sistem')),
          ButtonSegment(value: ThemeMode.light, label: Text('Terang')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Gelap')),
        ],
        selected: {mode},
        onSelectionChanged: (s) => context.read<ThemeCubit>().set(s.first),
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
    final held = await AssistBridge.isAssistant();
    if (mounted) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(TablerIcons.sparkles),
    title: const Text('Asisten default'),
    subtitle: Text(
      _held == true
          ? 'Aktif. Tahan tombol power untuk bertanya tentang apa pun di layar.'
          : 'Jadikan Sora asisten HP, lalu tanya tentang apa pun di layar.',
    ),
    trailing: _held == true
        ? Icon(TablerIcons.circleCheckFilled, color: Theme.of(context).colorScheme.primary)
        : const Icon(TablerIcons.chevronRight),
    onTap: AssistBridge.openSettings,
  );
}
