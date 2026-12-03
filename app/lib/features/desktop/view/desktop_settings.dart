// The computer's own section of the settings page: the assistant.
import 'package:material_ui/material_ui.dart';
import 'package:sora/src/bindings/bindings.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/l10n/native_text.dart';

class AssistantSection extends StatelessWidget {
  const AssistantSection(this.e, {super.key});
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.costText.isNotEmpty) Text(nativeText(context.l10n, v.costText)),
        OutlinedButton(onPressed: () => UiCommandReloadEnv().sendSignalToRust(), child: Text(context.l10n.engineReloadEnv)),
      ],
    );
  }
}
