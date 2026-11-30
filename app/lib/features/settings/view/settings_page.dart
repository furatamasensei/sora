// Settings, the same page on every device: the shared sections, then the platform's own (the engine's).
import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/readable.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../assistant/engine/assist_bridge.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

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
    body: BlocBuilder<EngineCubit, EngineState>(
      builder: (context, st) {
        final engine = context.read<EngineCubit>().engine;
        final v = st.view;
        return Readable(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            children: [
              _section(context, 'Kacamata', [Text(st.linkText)]),
              _section(context, 'Asisten', [
                if (Platform.isAndroid) const _DefaultAssistantRow(),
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
                                context.pop();
                              },
                        child: Text(v.voice < 0 ? 'Rekam suara' : 'Rekam ulang'),
                      ),
                      if (v.voice >= 0)
                        OutlinedButton(
                          onPressed: () {
                            // Forgetting restarts the mandatory setup on the home page.
                            engine.forgetVoice();
                            context.pop();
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
    contentPadding: EdgeInsets.zero,
    title: const Text('Jadikan Sora asisten default'),
    subtitle: Text(
      _held == true
          ? 'Sudah. Tahan tombol power (atau usap dari sudut bawah) untuk bertanya tentang apa pun di layar.'
          : 'Pilih Sora di halaman asisten digital, lalu tanya tentang apa pun di layar lewat gestur asisten.',
    ),
    trailing: Icon(_held == true ? Icons.check_circle : Icons.chevron_right),
    onTap: AssistBridge.openSettings,
  );
}
