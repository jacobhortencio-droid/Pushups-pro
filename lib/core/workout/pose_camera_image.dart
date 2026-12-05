import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// ML Kit takes packed NV21 on Android, not concatenated YUV_420_888 planes.
InputImage? poseCameraImage(
  CameraImage image,
  CameraDescription camera,
  DeviceOrientation orientation, {
  required bool android,
}) {
  final width = image.width;
  final height = image.height;
  if (width <= 0 || height <= 0) return null;
  final deviceDegrees = switch (orientation) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeLeft => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeRight => 270,
  };
  final sign = camera.lensDirection == CameraLensDirection.front ? 1 : -1;
  final rotation = InputImageRotationValue.fromRawValue(
    (camera.sensorOrientation + (android ? sign * deviceDegrees : 0)) % 360,
  );
  if (rotation == null) return null;
  final size = Size(width.toDouble(), height.toDouble());
  if (!android) {
    if (image.format.group != ImageFormatGroup.bgra8888 ||
        image.planes.length != 1) {
      return null;
    }
    final plane = image.planes.single;
    if (!_valid(plane, width, height, 4, 4)) return null;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: size,
        rotation: rotation,
        format: InputImageFormat.bgra8888,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  if (width.isOdd || height.isOdd) return null;
  final area = width * height;
  final packedLength = area + area ~/ 2;
  final planes = image.planes;
  Uint8List bytes;
  if (image.format.group == ImageFormatGroup.nv21 &&
      planes.length == 1 &&
      planes.single.bytesPerRow == width &&
      planes.single.bytes.length == packedLength) {
    bytes = planes.single.bytes;
  } else if (image.format.group == ImageFormatGroup.yuv420 &&
      planes.length == 3) {
    final y = planes[0], u = planes[1], v = planes[2];
    final cw = width ~/ 2, ch = height ~/ 2;
    if (!_valid(y, width, height, 1, 1) ||
        !_valid(u, cw, ch, 1, 1) ||
        !_valid(v, cw, ch, 1, 1)) {
      return null;
    }
    bytes = Uint8List(packedLength);
    _copy(y, width, height, bytes, 0, 1);
    _copy(v, cw, ch, bytes, area, 2);
    _copy(u, cw, ch, bytes, area + 1, 2);
  } else {
    return null;
  }
  return InputImage.fromBytes(
    bytes: bytes,
    metadata: InputImageMetadata(
      size: size,
      rotation: rotation,
      format: InputImageFormat.nv21,
      bytesPerRow: width,
    ),
  );
}

bool _valid(Plane plane, int width, int height, int fallback, int pixelBytes) {
  final stride = plane.bytesPerPixel ?? fallback;
  final rowLength = (width - 1) * stride + pixelBytes;
  return stride >= pixelBytes &&
      plane.bytesPerRow >= rowLength &&
      plane.bytes.length >= (height - 1) * plane.bytesPerRow + rowLength;
}

void _copy(Plane plane, int w, int h, Uint8List out, int start, int step) {
  final source = plane.bytes;
  final pixelStride = plane.bytesPerPixel ?? 1;
  for (var row = 0; row < h; row++) {
    var offset = row * plane.bytesPerRow;
    if (pixelStride == 1 && step == 1) {
      out.setRange(start, start + w, source, offset);
      start += w;
    } else {
      for (var x = 0; x < w; x++, offset += pixelStride, start += step) {
        out[start] = source[offset];
      }
    }
  }
}
