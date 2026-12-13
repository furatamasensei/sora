import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/chip_row.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../../todo/view/widgets/marquee_text.dart';
import '../../data/med_days.dart';

/// One dose of the chosen day: the medicine, how much and when, and the box that records it taken (a second tap opens
/// it again). A tap on the rest of the card opens the medicine's detail.
class DoseTile extends StatelessWidget {
  const DoseTile({super.key, required this.dose, required this.onToggle, required this.onOpen});

  final Dose dose;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final med = dose.medicine;
    final taken = dose.taken;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        leading: Checkbox(shape: const CircleBorder(), value: taken, onChanged: (_) => onToggle()),
        // struck through and dimmed once taken, like a done task
        title: MarqueeText(
          med.name,
          style: taken
              ? TextStyle(decoration: TextDecoration.lineThrough, color: t.colorScheme.onSurfaceVariant)
              : null,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ChipRow(
            children: [
              InfoChip(icon: TablerIcons.pill, text: medDoseLabel(context.l10n, med.amount, med.unit)),
              InfoChip(icon: TablerIcons.clock, text: dose.slot.time),
              if (taken) InfoChip(icon: TablerIcons.check, text: dose.takenTime!),
            ],
          ),
        ),
        onTap: onOpen,
      ),
    );
  }
}
