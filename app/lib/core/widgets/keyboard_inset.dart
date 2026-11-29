import 'package:material_ui/material_ui.dart';

/// Keeps [child] above the on-screen keyboard. Only this widget reads the keyboard's height, so while the keyboard
/// slides in (a new height every frame) [child] is not rebuilt: a sheet that read it itself rebuilt all its fields per
/// frame, 70 ms each on the phone, and the keyboard stuttered.
class KeyboardInset extends StatelessWidget {
  const KeyboardInset({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), child: child);
}
