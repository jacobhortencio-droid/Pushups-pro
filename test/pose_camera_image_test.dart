import 'dart:typed_data';

import 'package:camera/camera.dart';
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flexoes_pro/core/workout/pose_camera_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

void main() {
  const front = CameraDescription(
    name: 'front',
    lensDirection: CameraLensDirection.front,
    sensorOrientation: 270,
  );
  const back = CameraDescription(
    name: 'rear',
    lensDirection: CameraLensDirection.back,
    sensorOrientation: 90,
  );
  CameraImagePlane plane(List<int> values, int row, int pixel) =>
      CameraImagePlane(
        bytes: Uint8List.fromList(values),
        bytesPerRow: row,
        bytesPerPixel: pixel,
      );

  CameraImage yuv({bool short = false}) =>
      CameraImage.fromPlatformInterface(CameraImageData(
        format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
        height: 2,
        width: 4,
        planes: [
          plane([1, 2, 3, 4, 99, 5, 6, 7, 8], 5, 1),
          plane(short ? [21] : [21, 99, 22], 4, 2),
          plane([31, 99, 32], 4, 2),
        ],
      ));

  test('converte YUV com padding e crominância intercalada para NV21', () {
    final result = poseCameraImage(yuv(), front, DeviceOrientation.portraitUp,
        android: true)!;
    expect(result.bytes, [1, 2, 3, 4, 5, 6, 7, 8, 31, 21, 32, 22]);
    expect(result.metadata!.format, InputImageFormat.nv21);
    expect(result.metadata!.bytesPerRow, 4);
    expect(result.metadata!.rotation, InputImageRotation.rotation270deg);
  });

  test('usa a orientação do aparelho com compensação diferente por lente', () {
    const orientations = DeviceOrientation.values;
    expect(
      orientations.map((o) => poseCameraImage(yuv(), front, o, android: true)!
          .metadata!
          .rotation
          .rawValue),
      [270, 0, 90, 180],
    );
    expect(
      orientations.map((o) => poseCameraImage(yuv(), back, o, android: true)!
          .metadata!
          .rotation
          .rawValue),
      [90, 0, 270, 180],
    );
  });

  test('rejeita buffers truncados antes de chamar ML Kit', () {
    expect(
      poseCameraImage(yuv(short: true), front, DeviceOrientation.portraitUp,
          android: true),
      isNull,
    );
  });
}
