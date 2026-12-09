import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:sora/features/chat/data/chat_bridge.dart';

/// 1.5 MB of base64, matching the server's `MAX_IMAGE`.
const int maxLiveFrameBase64 = 1572864;

/// Wraps [jpegBytes] as a chat image [Attachment], or returns null if empty or over [maxLiveFrameBase64].
Attachment? buildCameraAttachment(Uint8List jpegBytes) {
  if (jpegBytes.isEmpty) return null;
  final b64Len = ((jpegBytes.length + 2) ~/ 3) * 4;
  if (b64Len > maxLiveFrameBase64) return null;
  return Attachment(name: 'camera.jpg', mime: 'image/jpeg', bytes: jpegBytes);
}

/// Picks the first camera matching [preferred], falling back to the first available camera or null.
CameraDescription? pickCamera(
  List<CameraDescription> cameras, {
  CameraLensDirection preferred = CameraLensDirection.back,
}) {
  if (cameras.isEmpty) return null;
  for (final c in cameras) {
    if (c.lensDirection == preferred) return c;
  }
  return cameras.first;
}
