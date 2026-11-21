import 'package:material_ui/material_ui.dart';

import 'info_chip.dart';

/// A "+ something" chip beside a task's chips: where a missing piece (deadline, tag, attachment) is added. The same
/// chip as the others, with a "+" in front of its name.
class AddChip extends StatelessWidget {
  const AddChip({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Tambah $label',
    excludeSemantics: true,
    child: GestureDetector(onTap: onTap, child: InfoChip(icon: icon, text: '+ $label')),
  );
}
