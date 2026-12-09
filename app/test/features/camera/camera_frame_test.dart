import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/camera/data/camera_frame.dart';

void main() {
  group('buildCameraAttachment', () {
    test('returns null for empty bytes', () {
      expect(buildCameraAttachment(Uint8List(0)), isNull);
    });

    test('wraps valid JPEG bytes under 1.5 MB base64', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final a = buildCameraAttachment(bytes);
      expect(a, isNotNull);
      expect(a!.name, 'camera.jpg');
      expect(a.mime, 'image/jpeg');
      expect(a.bytes, bytes);
    });

    test('returns null when base64 exceeds maxLiveFrameBase64', () {
      final oversized = Uint8List((maxLiveFrameBase64 * 3 ~/ 4) + 8);
      expect(buildCameraAttachment(oversized), isNull);
    });
  });

  group('pickCamera', () {
    const back = CameraDescription(name: '0', lensDirection: CameraLensDirection.back, sensorOrientation: 90);
    const front = CameraDescription(name: '1', lensDirection: CameraLensDirection.front, sensorOrientation: 270);

    test('returns null for empty list', () {
      expect(pickCamera(const []), isNull);
    });

    test('prefers requested lens direction and falls back to first', () {
      expect(pickCamera([front, back], preferred: CameraLensDirection.back), back);
      expect(pickCamera([back, front], preferred: CameraLensDirection.front), front);
      expect(pickCamera([front], preferred: CameraLensDirection.back), front);
    });
  });
}
