import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Asks for one line of text; null when cancelled.
Future<String?> askText(BuildContext context, {required String title, required String action, String initial = '', String? hint, String? body}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (body != null) ...[Text(body), const SizedBox(height: 12)],
          TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.l10n.shellDialogCancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(action)),
      ],
    ),
  );
}

/// Asks to confirm something that can't be undone; `destructive` paints the action red.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  String? action,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l10n.shellDialogCancel)),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(backgroundColor: c.error, foregroundColor: c.onError)
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action ?? context.l10n.shellDialogDelete),
            ),
          ],
        );
      },
    ) ==
    true;

/// Shows a one-shot message.
void toast(BuildContext context, String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
