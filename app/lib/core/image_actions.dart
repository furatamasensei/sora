// What the owner can do with a picture Sora drew, in one place: save it to the phone's gallery, or send it on. The
// chat's preview and the Library's viewer both use these, so the two never drift apart.
import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/l10n.dart';
import 'widgets/dialogs.dart';

/// Saves [bytes] to the phone's gallery as `sora-<id>`, saying how it went.
Future<void> savePicture(BuildContext context, Uint8List bytes, String id) async {
  final l = context.l10n;
  try {
    if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
      if (context.mounted) toast(context, l.librarySaveFailed);
      return;
    }
    await Gal.putImageBytes(bytes, name: 'sora-$id');
    if (context.mounted) toast(context, l.librarySaved);
  } catch (_) {
    if (context.mounted) toast(context, l.librarySaveFailed);
  }
}

/// Sends [bytes] through the phone's share sheet as a JPEG file.
Future<void> sharePicture(Uint8List bytes, String id) async {
  final file = File('${(await getTemporaryDirectory()).path}/sora-$id.jpg');
  await file.writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/jpeg')]));
}
