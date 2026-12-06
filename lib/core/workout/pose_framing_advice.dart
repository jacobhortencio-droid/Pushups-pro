import 'dart:math' as math;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

enum PoseFramingAdvice {
  noBody,
  incomplete,
  nearEdge,
  small,
  adjustSide,
  ready;

  /// Advisory only, independent of the repetition detector.
  static PoseFramingAdvice estimate(
    Pose? pose,
    InputImageMetadata? image, {
    required double maximumTorsoTilt,
  }) {
    if (pose == null || pose.landmarks.isEmpty) return noBody;
    if (image == null) return incomplete;
    final rotated = image.rotation == InputImageRotation.rotation90deg ||
        image.rotation == InputImageRotation.rotation270deg;
    final width = rotated ? image.size.height : image.size.width;
    final height = rotated ? image.size.width : image.size.height;
    if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      return incomplete;
    }

    // Model positions are in the oriented input image. A preview may use
    // different dimensions, so never use them for the bounds or scale.
    var best = incomplete;
    for (final side in [_left, _right]) {
      final landmarks = [for (final type in side) pose.landmarks[type]];
      if (landmarks.any((p) =>
          p == null ||
          !p.x.isFinite ||
          !p.y.isFinite ||
          !p.likelihood.isFinite ||
          p.likelihood < .55)) {
        continue;
      }
      final points = landmarks.cast<PoseLandmark>();
      final dx = points[3].x - points[0].x;
      final dy = points[3].y - points[0].y;
      final span = math.sqrt(dx * dx + dy * dy);
      final marginX = width * .04, marginY = height * .04;
      final atEdge = points.any((p) =>
          p.x < marginX ||
          p.x > width - marginX ||
          p.y < marginY ||
          p.y > height - marginY);
      final tilt = math.atan2(dy.abs(), dx.abs()) * 180 / math.pi;
      final advice = atEdge
          ? nearEdge
          : span < math.max(48, math.min(width, height) * .16)
              ? small
              : tilt > maximumTorsoTilt
                  ? adjustSide
                  : ready;
      // A well-framed arm is sufficient even if the other is hidden or clipped.
      if (advice.index > best.index) best = advice;
    }
    return best;
  }

  static const _left = [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.leftElbow,
    PoseLandmarkType.leftWrist,
    PoseLandmarkType.leftHip,
  ];
  static const _right = [
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.rightElbow,
    PoseLandmarkType.rightWrist,
    PoseLandmarkType.rightHip,
  ];
}

/// Require a short run of consistent samples instead of flashing advice on
/// every frame. Stores only categories, never image bytes or landmarks.
final class StableFramingAdvice {
  PoseFramingAdvice? _current;
  PoseFramingAdvice? get current => _current;
  PoseFramingAdvice? _candidate;
  int _matchingFrames = 0;

  /// Returns true only when the visible advice changes.
  bool update(PoseFramingAdvice advice) {
    if (advice != _candidate) {
      _candidate = advice;
      _matchingFrames = 1;
    } else if (_matchingFrames < 3) {
      _matchingFrames++;
    }
    if (_current == advice || _matchingFrames < 3) return false;
    _current = advice;
    return true;
  }

  void reset() {
    _current = null;
    _candidate = null;
    _matchingFrames = 0;
  }
}
