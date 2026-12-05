// The computer's own camera (any brand: camera_desktop picks Media Foundation, AVFoundation or V4L2), as a JPEG.
import 'dart:io';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';

/// One still from the first camera listed, as JPEG bytes. 720p keeps the base64 under the chat's 1.5 MB limit, and
/// the short reason on every failure is read by the model (same messages the Rust webcam gave).
Future<Uint8List> captureCamera() async {
  final platform = CameraPlatform.instance;
  final List<CameraDescription> cameras;
  try {
    cameras = await platform.availableCameras();
  } catch (e) {
    throw 'webcam tidak bisa dibuka: $e'; // l10n-ignore: tool result read by the model
  }
  if (cameras.isEmpty) throw 'tidak ada webcam'; // l10n-ignore: tool result read by the model

  final int id;
  try {
    id = await platform.createCameraWithSettings(
      cameras.first,
      const MediaSettings(
        resolutionPreset: ResolutionPreset.medium,
        enableAudio: false,
      ),
    );
  } catch (e) {
    throw 'webcam tidak bisa dibuka: $e'; // l10n-ignore: tool result read by the model
  }

  XFile? shot;
  try {
    await platform.initializeCamera(id);
    // the first frames come before auto-exposure settles (dark or green): let it settle
    await Future<void>.delayed(const Duration(milliseconds: 500));
    shot = await platform.takePicture(id);
    final bytes = await shot.readAsBytes();
    if (bytes.length < 2 || bytes[0] != 0xff || bytes[1] != 0xd8) {
      throw 'foto dari saat itu tidak tersedia (kamera belum siap)'; // l10n-ignore: tool result read by the model
    }
    return bytes;
  } on CameraException catch (e) {
    throw 'webcam tidak memberi gambar: ${e.description ?? e.code}'; // l10n-ignore: tool result read by the model
  } finally {
    await platform.dispose(id);
    // camera_desktop writes the still to a temp file: it must not stay there
    if (shot != null) {
      try {
        await File(shot.path).delete();
      } catch (_) {
        // already gone
      }
    }
  }
}
