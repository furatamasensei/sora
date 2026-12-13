// The computer's own tools (specs/035-drop-rust T035, T036). The names, arguments and result text the model reads
// are English (specs/043); this is their only copy once Rust is gone.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';

import '../assistant/engine/device_tools.dart';
import 'camera.dart';
import 'screenshot.dart';

/// The computer's device tools: camera and photo only where a camera answered, always the screen.
Future<DeviceTools> desktopDeviceTools() async {
  final cameraSpecs = await desktopCameraSpecs();
  return DeviceTools(specs: [...cameraSpecs, _screenSpec], runner: _run);
}

/// Immediate desktop device tools (screen only), so startup never blocks on camera enumeration.
DeviceTools desktopDeviceToolsImmediate() => DeviceTools(specs: [_screenSpec], runner: _run);

/// Enumerates cameras off the startup critical path; returns the camera tool specs when a camera exists.
Future<List<Map<String, dynamic>>> desktopCameraSpecs() async {
  if (!await _hasCamera()) return const [];
  return [
    _spec(
      'look_camera',
      'See the camera photo (1600x1200) taken when the user finishes speaking. Only for questions about an object or writing the user is showing ("ini apa" = "what is this", "baca/terjemahkan tulisan ini" = "read/translate this writing"). Do not use it for general questions.', // l10n-ignore: tool spec sent to the model
    ),
    _spec(
      'take_photo',
      'Take a photo when the user finishes speaking and SAVE it on the computer; the photo is also attached. Use it when the user asks to be photographed ("foto ini", "fotoin", "jepret" = "photo of this", "take a photo", "snap it").', // l10n-ignore: tool spec sent to the model
    ),
  ];
}

final Map<String, dynamic> _screenSpec = _spec(
  'look_screen',
  'The screen the user is looking at: the laptop screen when this tool is called, or the phone screen when the user calls Sora through the assistant gesture. For "ini apa" ("what is this"), writing, an error or a code visible on the screen.', // l10n-ignore: tool spec sent to the model
);

Map<String, dynamic> _spec(String name, String description) => {
  'type': 'function',
  'function': {
    'name': name,
    'description': description, // l10n-ignore: tool spec sent to the model
    'parameters': {'type': 'object', 'properties': <String, dynamic>{}},
  },
};

/// A machine without a camera (or without the camera stack) declares no camera tool.
Future<bool> _hasCamera() async {
  try {
    return (await CameraPlatform.instance.availableCameras()).isNotEmpty;
  } catch (_) {
    return false;
  }
}

Future<DeviceResult> _run(String name, Map<String, dynamic> args) async {
  switch (name) {
    case 'look_camera':
      final jpeg = await captureCamera();
      return (
        text: 'Photo taken and attached to the next message.', // l10n-ignore: tool result read by the model
        image: base64Encode(jpeg),
      );
    case 'take_photo':
      final jpeg = await captureCamera();
      return (text: await _save(jpeg), image: base64Encode(jpeg));
    case 'look_screen':
      final jpeg = await captureScreen();
      return (
        text: 'Screenshot attached to the next message.', // l10n-ignore: tool result read by the model
        image: base64Encode(jpeg),
      );
  }
  throw 'tool $name does not exist on this computer'; // l10n-ignore: tool result read by the model
}

/// take_photo saves where the host did: `home/esp32-checker/photos/IMG_<local time>.jpg`.
Future<String> _save(Uint8List jpeg) async {
  final path = '${_home()}/esp32-checker/photos/${_stamp(DateTime.now())}.jpg';
  try {
    await Directory(File(path).parent.path).create(recursive: true);
    await File(path).writeAsBytes(jpeg, flush: true);
    return 'Photo saved ($path) and attached to the next message.'; // l10n-ignore: tool result read by the model
  } catch (e) {
    return 'Photo taken but FAILED to save: $e. The photo is attached to the next message.'; // l10n-ignore: tool result read by the model
  }
}

String _home() =>
    Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? '.';

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'IMG_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
}
