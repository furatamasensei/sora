// Settings, the same page on every device: the shared sections, then the platform's own (the engine's).
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'engine.dart';
import 'home.dart' show wideLayout;

/// A page's content kept to a readable width on a wide screen, as on a phone below it.
class Readable extends StatelessWidget {
  const Readable({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: wideLayout - 80),
      child: child,
    ),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.engine});
  final Engine engine;

  Widget _section(BuildContext context, String title, List<Widget> children) => Padding(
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan')),
    body: ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final v = engine.view;
        return Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              _section(context, 'Kacamata', [Text(engine.linkText)]),
              _section(context, 'Asisten', [
                if (v != null && v.aiMissing.isNotEmpty) Text(v.aiHint),
                if (v != null && v.wake.isNotEmpty) Text('Kata panggilan: ${v.wake}'),
                if (v != null && v.providers.isNotEmpty) Text(v.providers),
                if (v != null && v.hasTts)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bacakan jawaban'),
                    value: v.speak,
                    onChanged: engine.setSpeak,
                  ),
              ]),
              if (v != null)
                _section(context, 'Suara pemilik', [
                  if (v.voice < 0)
                    const Text('Belum direkam: menjawab siapa saja.')
                  else ...[
                    Text('Ambang kemiripan ${v.voice.toStringAsFixed(2)}'),
                    Slider(value: v.voice.clamp(0.2, 0.8), min: 0.2, max: 0.8, onChanged: engine.setThreshold),
                  ],
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        onPressed: v.enrollStep > 0 || v.aiMissing.isNotEmpty
                            ? null
                            : () {
                                // Back to home, where the setup page takes over.
                                engine.startEnroll();
                                Navigator.pop(context);
                              },
                        child: Text(v.voice < 0 ? 'Rekam suara' : 'Rekam ulang'),
                      ),
                      if (v.voice >= 0)
                        OutlinedButton(
                          onPressed: () {
                            // Forgetting restarts the mandatory setup on the home page.
                            engine.forgetVoice();
                            Navigator.pop(context);
                          },
                          child: const Text('Lupakan suara'),
                        ),
                    ],
                  ),
                ]),
              for (final s in engine.extraSettings) _section(context, s.title, [s.build(context)]),
              if (v != null)
                _section(context, 'Log', [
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
        );
      },
    ),
  );
}

/// Devices & permissions, the same page everywhere: every capability this device could have, what it is for, and
/// where it stands (not on this device / switched off / needs permission / ready). Asks only when the user taps.
class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, required this.engine});
  final Engine engine;

  @override
  State<PermissionsPage> createState() => _PermissionsState();
}

class _PermissionsState extends State<PermissionsPage> {
  Future<void> _grant(String name) async {
    await widget.engine.grant(name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.engine,
    builder: (context, _) {
      final caps = widget.engine.capabilities;
      final small = Theme.of(context).textTheme.bodySmall;
      // These two open a system settings screen instead of a dialog, so "all" leaves them to their own button.
      const settingsScreens = {'Baca notifikasi (pesan)', 'Tampil di atas app lain'};
      final missing = [
        for (final c in caps)
          if (c.state == CapState.needsPermission && !settingsScreens.contains(c.name)) c.name,
      ];
      return Scaffold(
        appBar: AppBar(title: const Text('Perangkat & izin')),
        body: Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              Text(
                'Yang dipakai Sora di perangkat ini. Yang tidak ada atau tidak diizinkan hanya mematikan fitur terkait.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              for (final c in caps)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(switch (c.state) {
                    CapState.ready => TablerIcons.circleCheck,
                    CapState.absent => TablerIcons.circleMinus,
                    _ => TablerIcons.alertCircle,
                  }, color: switch (c.state) {
                    CapState.ready => Colors.green,
                    CapState.absent => Colors.grey,
                    _ => Colors.orange,
                  }),
                  title: Text(c.name),
                  subtitle: Text(switch (c.state) {
                    CapState.absent => 'Tidak ada di perangkat ini. ${c.why}',
                    CapState.off => 'Mati: nyalakan di pengaturan perangkat. ${c.why}',
                    CapState.denied => 'Ditolak: izinkan di pengaturan perangkat. ${c.why}',
                    _ => c.why,
                  }, style: c.state == CapState.ready ? null : small),
                  trailing: c.state == CapState.needsPermission || c.state == CapState.denied
                      ? TextButton(onPressed: () => _grant(c.name), child: const Text('Izinkan'))
                      : null,
                ),
              const SizedBox(height: 16),
              if (missing.isNotEmpty)
                FilledButton(
                  onPressed: () async {
                    for (final name in missing) {
                      await _grant(name);
                    }
                  },
                  child: const Text('Izinkan semua'),
                ),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Lanjut')),
            ],
          ),
        ),
      );
    },
  );
}
