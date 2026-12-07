import 'dart:math' as math;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'push_up_pose_counter.dart';

/// Prefer the visible arm. A hidden ankle must not invalidate an otherwise
/// usable side view; the shoulder and hip still establish a prone torso.
class PushUpPoseGeometry {
  bool? _leftPreferred;

  void reset() => _leftPreferred = null;

  PushUpPoseSample? sample(Pose pose, DateTime at) {
    final left = _sample(pose, at, true);
    final right = _sample(pose, at, false);
    if (left == null && right == null) return null;
    final preferLeft = right == null ||
        (left != null &&
            left.confidence + (_leftPreferred == true ? 0.08 : 0) >=
                right.confidence + (_leftPreferred == false ? 0.08 : 0));
    _leftPreferred = preferLeft;
    return preferLeft ? left : right;
  }

  PushUpPoseSample? _sample(Pose pose, DateTime at, bool left) {
    final lm = pose.landmarks;
    final shoulder = lm[
        left ? PoseLandmarkType.leftShoulder : PoseLandmarkType.rightShoulder];
    final elbow =
        lm[left ? PoseLandmarkType.leftElbow : PoseLandmarkType.rightElbow];
    final wrist =
        lm[left ? PoseLandmarkType.leftWrist : PoseLandmarkType.rightWrist];
    final hip = lm[left ? PoseLandmarkType.leftHip : PoseLandmarkType.rightHip];
    if (!_usable(shoulder, .54) ||
        !_usable(elbow, .54) ||
        !_usable(wrist, .54) ||
        !_usable(hip, .48)) {
      return null;
    }
    final angle = _angle(shoulder!, elbow!, wrist!);
    if (angle == null) return null;
    final dx = hip!.x - shoulder.x;
    final dy = hip.y - shoulder.y;
    if (dx * dx + dy * dy < 16) return null;
    final tilt = math.atan2(dy.abs(), dx.abs()) * 180 / math.pi;
    final confidence =
        [shoulder, elbow, wrist].map((p) => p.likelihood).reduce(math.min);
    return PushUpPoseSample(
      elbowAngle: angle,
      bodyDeviation: tilt,
      confidence: confidence,
      at: at,
      trackedArm: left ? PushUpTrackedArm.left : PushUpTrackedArm.right,
    );
  }

  static bool _usable(PoseLandmark? point, double minimum) =>
      point != null &&
      point.x.isFinite &&
      point.y.isFinite &&
      point.likelihood.isFinite &&
      point.likelihood >= minimum;

  static double? _angle(PoseLandmark a, PoseLandmark b, PoseLandmark c) {
    final ux = a.x - b.x, uy = a.y - b.y;
    final vx = c.x - b.x, vy = c.y - b.y;
    if (ux * ux + uy * uy < 9 || vx * vx + vy * vy < 9) return null;
    return math.atan2((ux * vy - uy * vx).abs(), ux * vx + uy * vy) *
        180 /
        math.pi;
  }
}
