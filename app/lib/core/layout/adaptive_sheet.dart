import 'package:material_ui/material_ui.dart';

import 'window_size.dart';

/// A bottom sheet on a phone and a centred dialog (at most 560 wide) on a bigger window; Esc closes either.
Future<T?> showAdaptiveSheet<T>(BuildContext context, {required WidgetBuilder builder}) {
  if (WindowSize.of(context) == WindowSize.compact) {
    return showModalBottomSheet<T>(context: context, showDragHandle: true, isScrollControlled: true, builder: builder);
  }
  return showDialog<T>(
    context: context,
    builder: (dialog) => Dialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: builder(dialog)),
    ),
  );
}
