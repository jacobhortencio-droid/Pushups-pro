import 'dart:typed_data';

import 'package:camera/camera.dart';
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flexoes_pro/core/workout/camera_framing_light.dart';
import 'package:flutter_test/flutter_test.dart';

CameraImage _image(
  ImageFormatGroup group,
  Uint8List bytes, {
  required int bytesPerRow,
  int? bytesPerPixel,
}) =>
    CameraImage.fromPlatformInterface(CameraImageData(
      format: CameraImageFormat(group, raw: 0),
      planes: [
        CameraImagePlane(
          bytes: bytes,
          bytesPerRow: bytesPerRow,
          bytesPerPixel: bytesPerPixel,
        ),
      ],
      height: 8,
      width: 8,
    ));

void main() {
  test('usa luminância Y, sem confundir padding de linha com luz', () {
    const stride = 11;
    final bytes = Uint8List(stride * 8)..fillRange(0, stride * 8, 255);
    for (var y = 0; y < 8; y++) {
      bytes.fillRange(stride * y, stride * y + 8, 20);
    }
    final frame = _image(ImageFormatGroup.yuv420, bytes, bytesPerRow: stride);
    expect(estimateCameraImageLight(frame), CameraImageLight.dim);
    bytes.fillRange(0, stride * 8, 90);
    expect(estimateCameraImageLight(frame), CameraImageLight.sufficient);
  });

  test('BGRA usa os canais de cor, não o valor do canal alfa', () {
    final bytes = Uint8List(8 * 8 * 4);
    for (var offset = 0; offset < bytes.length; offset += 4) {
      bytes[offset + 3] = 255;
    }
    final frame = _image(ImageFormatGroup.bgra8888, bytes, bytesPerRow: 32);
    expect(estimateCameraImageLight(frame), CameraImageLight.dim);
    for (var offset = 0; offset < bytes.length; offset += 4) {
      bytes[offset + 1] = 160;
    }
    expect(estimateCameraImageLight(frame), CameraImageLight.sufficient);
  });

  test('não dá diagnóstico para um buffer curto, stride ou formato inválido',
      () {
    expect(
        estimateCameraImageLight(
            _image(ImageFormatGroup.nv21, Uint8List(8), bytesPerRow: 8)),
        isNull);
    expect(
        estimateCameraImageLight(_image(
            ImageFormatGroup.bgra8888, Uint8List(256),
            bytesPerRow: 32, bytesPerPixel: 2)),
        isNull);
    expect(
        estimateCameraImageLight(
            _image(ImageFormatGroup.jpeg, Uint8List(64), bytesPerRow: 8)),
        isNull);
  });
}
