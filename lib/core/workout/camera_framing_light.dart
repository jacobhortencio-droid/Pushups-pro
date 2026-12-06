import 'package:camera/camera.dart';

/// A coarse estimate of image brightness, not a sensor or exposure reading.
/// Samples a fixed grid in the live frame without copying or storing its bytes.
enum CameraImageLight { dim, sufficient }

CameraImageLight? estimateCameraImageLight(CameraImage image) {
  if (image.width < 6 || image.height < 6 || image.planes.isEmpty) return null;
  final plane = image.planes.first;
  final bgra = image.format.group == ImageFormatGroup.bgra8888;
  if (!bgra &&
      image.format.group != ImageFormatGroup.yuv420 &&
      image.format.group != ImageFormatGroup.nv21) {
    return null;
  }
  final step = plane.bytesPerPixel ?? (bgra ? 4 : 1);
  final sampleWidth = bgra ? 3 : 1;
  if (step < sampleWidth || plane.bytesPerRow <= 0) return null;
  var total = 0;
  for (var row = 1; row <= 5; row++) {
    final y = row * image.height ~/ 6;
    for (var column = 1; column <= 5; column++) {
      final x = column * image.width ~/ 6;
      final offset = y * plane.bytesPerRow + x * step;
      if (x * step + sampleWidth > plane.bytesPerRow ||
          offset + sampleWidth > plane.bytes.length) {
        return null;
      }
      total += bgra
          ? (29 * plane.bytes[offset] +
                  150 * plane.bytes[offset + 1] +
                  77 * plane.bytes[offset + 2]) ~/
              256
          : plane.bytes[offset];
    }
  }
  return total < 45 * 25 ? CameraImageLight.dim : CameraImageLight.sufficient;
}
