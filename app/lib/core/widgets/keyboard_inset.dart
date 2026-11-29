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

/// For a page without text fields of its own: hides the keyboard's height from [child], so a keyboard opened over it
/// (in a sheet) does not rebuild the page every frame of its slide (Scaffold, TabBar, grids: 10-20 ms a frame).
class IgnoreKeyboard extends StatelessWidget {
  const IgnoreKeyboard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.removeViewInsets(context: context, removeBottom: true, child: child);
}
