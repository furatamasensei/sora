// The computer's own section of the settings page: the assistant.
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/l10n/l10n.dart';

class AssistantSection extends StatelessWidget {
  const AssistantSection(this.e, {super.key});
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      OutlinedButton(
        onPressed: e.reloadEnv,
        child: Text(context.l10n.engineReloadEnv),
      ),
    ],
  );
}
