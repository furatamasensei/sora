// The computer's own tools (specs/035-drop-rust T035, T036). The names, arguments and result text are the ones
// core/src/tools.rs gave the model, so answers stay the same; this is their only copy once Rust is gone.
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
      'lihat_kamera',
      'Lihat foto kamera (1600x1200) yang diambil saat pengguna selesai bicara. Hanya untuk pertanyaan tentang benda/tulisan yang sedang ditunjukkan pengguna ("ini apa", "baca/terjemahkan tulisan ini"). Jangan dipakai untuk pertanyaan umum.', // l10n-ignore: tool spec sent to the model
    ),
    _spec(
      'ambil_foto',
      'Ambil foto saat pengguna selesai bicara dan SIMPAN di komputer; fotonya juga dilampirkan. Pakai saat pengguna minta difoto/difotokan ("foto ini", "fotoin", "jepret").', // l10n-ignore: tool spec sent to the model
    ),
  ];
}

final Map<String, dynamic> _screenSpec = _spec(
  'lihat_layar',
  'Layar yang sedang dilihat pengguna: layar laptop saat tool ini dipanggil, atau layar HP saat pengguna memanggil Sora lewat gestur asisten. Untuk "ini apa", tulisan, error atau kode yang terlihat di layar.', // l10n-ignore: tool spec sent to the model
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
    case 'lihat_kamera':
      final jpeg = await captureCamera();
      return (
        text: 'Foto berhasil diambil dan dilampirkan di pesan berikutnya.', // l10n-ignore: tool result read by the model
        image: base64Encode(jpeg),
      );
    case 'ambil_foto':
      final jpeg = await captureCamera();
      return (text: await _save(jpeg), image: base64Encode(jpeg));
    case 'lihat_layar':
      final jpeg = await captureScreen();
      return (
        text: 'Tangkapan layar dilampirkan di pesan berikutnya.', // l10n-ignore: tool result read by the model
        image: base64Encode(jpeg),
      );
  }
  throw 'alat $name tidak ada di komputer ini'; // l10n-ignore: tool result read by the model
}

/// ambil_foto saves where the host did: `home/esp32-checker/photos/IMG_<local time>.jpg`.
Future<String> _save(Uint8List jpeg) async {
  final path = '${_home()}/esp32-checker/photos/${_stamp(DateTime.now())}.jpg';
  try {
    await Directory(File(path).parent.path).create(recursive: true);
    await File(path).writeAsBytes(jpeg, flush: true);
    return 'Foto tersimpan ($path) dan dilampirkan di pesan berikutnya.'; // l10n-ignore: tool result read by the model
  } catch (e) {
    return 'Foto berhasil diambil tapi GAGAL disimpan: $e. Foto dilampirkan di pesan berikutnya.'; // l10n-ignore: tool result read by the model
  }
}

String _home() =>
    Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? '.';

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'IMG_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
}
