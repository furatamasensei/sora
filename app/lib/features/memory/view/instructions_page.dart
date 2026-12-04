import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/instructions_cubit.dart';
import '../data/memory_repository.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// What the owner wrote about themselves and how Sora should answer. Saved a moment after typing; every device,
/// text and voice chat uses it on the next message.
class InstructionsPage extends StatelessWidget {
  const InstructionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider(create: (ctx) => InstructionsCubit(ctx.read<MemoryRepository>(), l10n: l10n)..load(), child: const _InstructionsView());
  }
}

class _InstructionsView extends StatefulWidget {
  const _InstructionsView();

  @override
  State<_InstructionsView> createState() => _InstructionsViewState();
}

class _InstructionsViewState extends State<_InstructionsView> {
  late final _cubit = context.read<InstructionsCubit>();
  late final _about = TextEditingController(text: _cubit.state.about);
  late final _style = TextEditingController(text: _cubit.state.style);

  @override
  void dispose() {
    _about.dispose();
    _style.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    return Scaffold(
      appBar: FadeAppBar(
        title: Text(l.instructionsTitle),
        actions: [
          BlocBuilder<InstructionsCubit, InstructionsState>(
            builder: (context, s) => Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  s.saved ? l.instructionsSaved : l.instructionsSaving,
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(l.instructionsIntro, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            _Field(controller: _about, label: l.instructionsAbout, hint: l.instructionsAboutHint, onChanged: _cubit.setAbout),
            const SizedBox(height: 20),
            _Field(controller: _style, label: l.instructionsStyle, hint: l.instructionsStyleHint, onChanged: _cubit.setStyle),
          ],
        ),
      ),
    );
  }
}

/// One instruction: 1500 characters at most, with its own counter (Material draws it under the field).
class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label, required this.hint, required this.onChanged});
  final TextEditingController controller;
  final String label;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        onChanged: onChanged,
        minLines: 4,
        maxLines: 10,
        maxLength: 1500,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder(), alignLabelWithHint: true),
      ),
    ],
  );
}
